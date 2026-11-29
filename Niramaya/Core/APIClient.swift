import Foundation

struct APIError: Error, LocalizedError {
    let code: String
    let message: String
    let status: Int
    var errorDescription: String? { L.error(code, fallback: message.isEmpty ? L.t("error.generic") : message) }
}

struct Envelope<T: Decodable>: Decodable {
    let data: T?
    let error: ErrorBody?
    struct ErrorBody: Decodable { let code: String; let message: String }
}

struct Empty: Codable {}
struct AnyEncodable: Encodable {
    private let encodeFn: (Encoder) throws -> Void
    init(_ v: some Encodable) { encodeFn = v.encode }
    func encode(to encoder: Encoder) throws { try encodeFn(encoder) }
}

enum JSON {
    static func camel(_ s: String) -> String {
        guard s.contains("_"), !s.hasPrefix("_") else { return s }
        let parts = s.split(separator: "_", omittingEmptySubsequences: false)
        return parts.enumerated().map { $0.offset == 0 ? String($0.element) : $0.element.prefix(1).uppercased() + $0.element.dropFirst() }.joined()
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        // Keys that look like data (ids, source keys) are dictionary keys, not fields: leave them alone.
        d.keyDecodingStrategy = .custom { keys in
            let k = keys.last!.stringValue
            return AnyKey(stringValue: (k.contains(":") || k.contains("-") || k.contains("|")) ? k : camel(k))!
        }
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            if let date = parseDate(s) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Bad date \(s)"))
        }
        return d
    }()

    static func parseDate(_ raw: String) -> Date? {
        let s = raw.replacingOccurrences(of: #"(\.\d{3})\d+"#, with: "$1", options: .regularExpression)
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = Config.tz
        f.formatOptions = [.withInternetDateTime, .withTimeZone, .withColonSeparatorInTimeZone]
        return f.string(from: d)
    }

    static let encoder: JSONEncoder = { let e = JSONEncoder(); return e }()
}

struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

actor APIClient {
    static let shared = APIClient()
    private let urlSession: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()
    private var refreshTask: Task<Bool, Never>?
    private var onSignedOut: (@Sendable () -> Void)?

    /// Renew the access token now (the live socket was closed because it expired). Same single flight as any request.
    func renewSession() async -> Bool { await refresh() }

    func setSignedOutHandler(_ f: @escaping @Sendable () -> Void) { onSignedOut = f }

    private func build(_ method: String, _ path: String, body: Data?, contentType: String?, auth: Bool) -> URLRequest {
        var url = Config.baseURL
        if let q = path.firstIndex(of: "?") {
            url = URL(string: String(path[..<q]), relativeTo: url)!.absoluteURL
            var c = URLComponents(url: url, resolvingAgainstBaseURL: true)!
            c.percentEncodedQuery = String(path[path.index(after: q)...])
            url = c.url!
        } else { url = URL(string: path, relativeTo: url)!.absoluteURL }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.httpBody = body
        if let contentType { r.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        if auth, let t = Keychain.get("access") { r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        r.setValue(L.code, forHTTPHeaderField: "Accept-Language")
        return r
    }

    private func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (d, r) = try await urlSession.data(for: req)
            return (d, r as! HTTPURLResponse)
        } catch {
            throw APIError(code: "NETWORK_ERROR", message: "Cannot reach the server.", status: 0)
        }
    }

    /// One refresh at a time. The server rotates refresh tokens, so two refreshes at once would end the session.
    private func refresh() async -> Bool {
        if let t = refreshTask { return await t.value }
        let t = Task<Bool, Never> {
            guard let rt = Keychain.get("refresh") else { return false }
            var req = URLRequest(url: URL(string: "/api/auth/refresh", relativeTo: Config.baseURL)!.absoluteURL)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["refresh_token": rt])
            guard let (d, r) = try? await urlSession.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200,
                  let env = try? JSON.decoder.decode(Envelope<TokenPair>.self, from: d), let pair = env.data else { return false }
            Keychain.set(pair.accessToken, for: "access")
            Keychain.set(pair.refreshToken, for: "refresh")
            return true
        }
        refreshTask = t
        let ok = await t.value
        refreshTask = nil
        if !ok { Keychain.remove("access"); Keychain.remove("refresh"); onSignedOut?() }
        return ok
    }

    private func decodeFailure(_ data: Data, _ status: Int) -> APIError {
        if let env = try? JSON.decoder.decode(Envelope<Empty>.self, from: data), let e = env.error { return APIError(code: e.code, message: e.message, status: status) }
        return APIError(code: status >= 500 ? "SERVER_UNREACHABLE" : "UNKNOWN", message: "", status: status)
    }

    private func perform(_ method: String, _ path: String, body: Data?, contentType: String?, auth: Bool, retry: Bool) async throws -> Data {
        let (data, resp) = try await send(build(method, path, body: body, contentType: contentType, auth: auth))
        if (200..<300).contains(resp.statusCode) { return data }
        let err = decodeFailure(data, resp.statusCode)
        if resp.statusCode == 401, auth, retry, err.code == "TOKEN_EXPIRED", await refresh() {
            return try await perform(method, path, body: body, contentType: contentType, auth: auth, retry: false)
        }
        if resp.statusCode == 401, auth, ["TOKEN_INVALID", "AUTH_REQUIRED", "TOKEN_EXPIRED"].contains(err.code) {
            Keychain.remove("access"); Keychain.remove("refresh"); onSignedOut?()
        }
        throw err
    }

    func get<T: Decodable>(_ path: String, as: T.Type = T.self) async throws -> T { try await call("GET", path, body: Optional<Empty>.none) }

    func call<T: Decodable, B: Encodable>(_ method: String, _ path: String, body: B? = nil, auth: Bool = true) async throws -> T {
        let payload = try body.map { try JSON.encoder.encode($0) }
        let data = try await perform(method, path, body: payload, contentType: payload == nil ? nil : "application/json", auth: auth, retry: true)
        guard let env = try? JSON.decoder.decode(Envelope<T>.self, from: data), let value = env.data ?? (T.self == Empty.self ? Empty() as? T : nil) else {
            throw APIError(code: "BAD_RESPONSE", message: "", status: 200)
        }
        return value
    }

    func post<T: Decodable, B: Encodable>(_ path: String, _ body: B, auth: Bool = true) async throws -> T { try await call("POST", path, body: body, auth: auth) }
    func post<T: Decodable>(_ path: String, as: T.Type = T.self) async throws -> T { try await call("POST", path, body: Optional<Empty>.none) }
    func delete<T: Decodable>(_ path: String, as: T.Type = T.self) async throws -> T { try await call("DELETE", path, body: Optional<Empty>.none) }

    /// For calls where only success matters (logout, language, marking a dose).
    func fire<B: Encodable>(_ method: String, _ path: String, body: B?, auth: Bool = true) async throws {
        let payload = try body.map { try JSON.encoder.encode($0) }
        _ = try await perform(method, path, body: payload, contentType: payload == nil ? nil : "application/json", auth: auth, retry: true)
    }

    /// Raw bytes, for the PDF.
    func bytes(_ path: String) async throws -> Data { try await perform("GET", path, body: nil, contentType: nil, auth: true, retry: true) }

    func multipart<T: Decodable>(_ path: String, fields: [String: String] = [:], file: (name: String, filename: String, mime: String, data: Data)) async throws -> T {
        let boundary = "niramaya-\(UUID().uuidString)"
        var body = Data()
        for (k, v) in fields { body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".data(using: .utf8)!) }
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(file.name)\"; filename=\"\(file.filename)\"\r\nContent-Type: \(file.mime)\r\n\r\n".data(using: .utf8)!)
        body.append(file.data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        let data = try await perform("POST", path, body: body, contentType: "multipart/form-data; boundary=\(boundary)", auth: true, retry: true)
        guard let env = try? JSON.decoder.decode(Envelope<T>.self, from: data), let v = env.data else { throw APIError(code: "BAD_RESPONSE", message: "", status: 200) }
        return v
    }

    /// POST raw bytes as the body (a recording for speech to text) and read the envelope.
    func rawUpload<T: Decodable>(_ path: String, body: Data, contentType: String) async throws -> T {
        let data = try await perform("POST", path, body: body, contentType: contentType, auth: true, retry: true)
        guard let env = try? JSON.decoder.decode(Envelope<T>.self, from: data), let v = env.data else { throw APIError(code: "BAD_RESPONSE", message: "", status: 200) }
        return v
    }

    /// Text to speech: raw 16 bit mono PCM and its sample rate (the X-Sample-Rate header).
    func speechAudio(_ path: String, json: [String: String]) async throws -> (pcm: Data, rate: Int) {
        let payload = try JSONSerialization.data(withJSONObject: json)
        var (data, resp) = try await send(build("POST", path, body: payload, contentType: "application/json", auth: true))
        if resp.statusCode == 401, await refresh() { (data, resp) = try await send(build("POST", path, body: payload, contentType: "application/json", auth: true)) }
        guard (200..<300).contains(resp.statusCode) else { throw decodeFailure(data, resp.statusCode) }
        return (data, Int(resp.value(forHTTPHeaderField: "X-Sample-Rate") ?? "") ?? 22050)
    }
}

// MARK: server sent events for the Ask stream

struct SSEEvent { let name: String; let data: Data }

extension APIClient {
    /// POST a JSON body and read `event:` / `data:` frames as they arrive.
    func stream<B: Encodable>(_ path: String, body: B) -> AsyncThrowingStream<SSEEvent, Error> {
        AsyncThrowingStream { cont in
            let task = Task {
                do {
                    try await self.runStream(path, body: body, retry: true, cont: cont)
                    cont.finish()
                } catch { cont.finish(throwing: error) }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }

    private func runStream<B: Encodable>(_ path: String, body: B, retry: Bool, cont: AsyncThrowingStream<SSEEvent, Error>.Continuation) async throws {
        var req = URLRequest(url: URL(string: path, relativeTo: Config.baseURL)!.absoluteURL)
        req.httpMethod = "POST"
        req.httpBody = try JSON.encoder.encode(body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue(L.code, forHTTPHeaderField: "Accept-Language")
        if let t = Keychain.get("access") { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        req.timeoutInterval = 60
        let bytes: URLSession.AsyncBytes, resp: URLResponse
        do { (bytes, resp) = try await URLSession.shared.bytes(for: req) } catch { throw APIError(code: "NETWORK_ERROR", message: "Cannot reach the server.", status: 0) }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {
            var data = Data(); for try await b in bytes { data.append(b) }
            let e = (try? JSON.decoder.decode(Envelope<Empty>.self, from: data))?.error
            if status == 401, retry, e?.code == "TOKEN_EXPIRED", await refreshForStream() { return try await runStream(path, body: body, retry: false, cont: cont) }
            throw APIError(code: e?.code ?? "UNKNOWN", message: e?.message ?? "", status: status)
        }
        var name = "message"
        for try await line in bytes.lines {
            if line.hasPrefix("event:") { name = line.dropFirst(6).trimmingCharacters(in: .whitespaces) }
            else if line.hasPrefix("data:") { cont.yield(SSEEvent(name: name, data: Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8))); name = "message" }
        }
    }

    fileprivate func refreshForStream() async -> Bool {
        guard let rt = Keychain.get("refresh") else { return false }
        var req = URLRequest(url: URL(string: "/api/auth/refresh", relativeTo: Config.baseURL)!.absoluteURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["refresh_token": rt])
        guard let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200,
              let pair = (try? JSON.decoder.decode(Envelope<TokenPair>.self, from: d))?.data else { return false }
        Keychain.set(pair.accessToken, for: "access"); Keychain.set(pair.refreshToken, for: "refresh")
        return true
    }
}
