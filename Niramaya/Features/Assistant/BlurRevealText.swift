import SwiftUI

/// Text whose newly arrived words fade in from a soft blur to sharp, the way modern AI apps reveal
/// a streaming answer. Words already on screen stay untouched; only appended words animate.
///
/// Layout stays native (`Text` wraps as usual). A custom `TextRenderer` draws each word run with
/// its own progress, and a `TimelineView` on a self-terminating schedule drives it, so nothing
/// ticks once the last word has landed.
struct BlurRevealText: View {
    let text: String
    var font: Font = .ui(18, relativeTo: .body)
    var color: Color = NirColor.ink
    var alignment: TextAlignment = .center
    /// Seconds each word takes to resolve.
    var wordDuration: Double = 0.42
    /// Seconds between one new word and the next (a long answer that is spoken reveals slower than one that is only read).
    var spacing: Double = 0.06
    var lineSpacing: CGFloat = 4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var starts: [Date] = []
    @State private var end: Date = .distantPast

    var body: some View {
        let words = Self.tokenize(text)
        TimelineView(RevealSchedule(end: end)) { context in
            words.enumerated()
                .reduce(Text("")) { partial, item in
                    let piece = item.element + (item.offset < words.count - 1 ? " " : "")
                    return Text("\(partial)\(Text(piece).customAttribute(WordTag(index: item.offset)))")
                }
                .font(font)
                .foregroundStyle(color)
                .lineSpacing(lineSpacing)
                .multilineTextAlignment(alignment)
                .textRenderer(
                    RevealRenderer(starts: starts, now: context.date, duration: wordDuration, simple: reduceMotion)
                )
        }
        .onChange(of: text, initial: true) { _, new in register(Self.tokenize(new).count) }
        .accessibilityLabel(Text(verbatim: text))
    }

    /// Words that appear beyond what was already seen get a start time, lightly staggered.
    private func register(_ count: Int) {
        guard count > starts.count else { return }
        let now = Date()
        let fresh = count - starts.count
        let spacing = min(self.spacing, 14 / Double(max(fresh, 1)))
        // Queue behind words that are still landing, so a burst never overlaps itself.
        let cursor = max(now, starts.last ?? now)
        for i in 0..<fresh {
            starts.append(cursor.addingTimeInterval(Double(i) * spacing))
        }
        end = (starts.last ?? now).addingTimeInterval(wordDuration + 0.05)
    }

    static func tokenize(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

// MARK: - Renderer

private struct WordTag: TextAttribute {
    var index: Int
}

private struct RevealRenderer: TextRenderer {
    var starts: [Date]
    var now: Date
    var duration: Double
    var simple: Bool

    var displayPadding: EdgeInsets { EdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0) }

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let tag = run[WordTag.self] else {
                    ctx.draw(run)
                    continue
                }
                // A word with no start time has not been registered yet: keep it hidden.
                guard tag.index < starts.count else { continue }
                let raw = now.timeIntervalSince(starts[tag.index]) / duration
                if raw >= 1 {
                    ctx.draw(run)
                } else if raw > 0 {
                    let eased = 1 - pow(1 - raw, 3)
                    var copy = ctx
                    copy.opacity = eased
                    if !simple {
                        copy.translateBy(x: 0, y: (1 - eased) * 5)
                        copy.addFilter(.blur(radius: (1 - eased) * 8))
                    }
                    copy.draw(run)
                }
            }
        }
    }
}

// MARK: - Schedule

/// Ticks at 30 fps until `end`, then stops for good. Restarting with a later `end` (new words)
/// starts a fresh run of ticks.
private struct RevealSchedule: TimelineSchedule {
    var end: Date

    func entries(from start: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(cursor: start, end: end, finished: false)
    }

    struct Entries: Sequence, IteratorProtocol {
        var cursor: Date
        var end: Date
        var finished: Bool

        mutating func next() -> Date? {
            if finished { return nil }
            let current = cursor
            if current >= end {
                finished = true
                return current
            }
            cursor = current.addingTimeInterval(1.0 / 30.0)
            return current
        }
    }
}
