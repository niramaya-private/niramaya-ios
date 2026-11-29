import SwiftUI

private struct OnRealtime: ViewModifier {
    @Environment(RealtimeClient.self) private var realtime
    let handler: (RealtimeEvent) async -> Void
    func body(content: Content) -> some View {
        // The task ends with the view. Each screen decides which events it refetches for.
        content.task { for await e in realtime.events() { await handler(e) } }
    }
}

extension View {
    /// Runs `handler` for every realtime event while this view is on screen, so a screen refetches the moment the server says something changed.
    func onRealtime(_ handler: @escaping (RealtimeEvent) async -> Void) -> some View { modifier(OnRealtime(handler: handler)) }
}
