import SwiftUI

// Headings, captions and figure strips: the website's type roles as views.
// Roles, not sizes, are the API (design-system section 2).

// MARK: - Page title

/// The page's one title in Bricolage 800 with the accent dot the web puts
/// before it ("• Budgets"), an optional meta line, and optional trailing
/// actions. Use it at the top of a scroll view when the navigation title is
/// hidden, or as the large title of a pushed screen.
struct KitPageTitle<Trailing: View>: View {
    let title: Text
    var meta: String?
    /// The page accent: a bucket colour or ink. `nil` draws no dot.
    var accent: Color?
    @ViewBuilder var trailing: Trailing

    init(_ title: LocalizedStringKey, meta: String? = nil, accent: Color? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = Text(title)
        self.meta = meta
        self.accent = accent
        self.trailing = trailing()
    }

    init(verbatim title: String, meta: String? = nil, accent: Color? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = Text(verbatim: title)
        self.meta = meta
        self.accent = accent
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 10) {
                    if let accent {
                        Circle().fill(accent).frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(NirColor.ink.opacity(0.12), lineWidth: 1))
                            .accessibilityHidden(true)
                    }
                    title
                        .font(.display(34, relativeTo: .largeTitle))
                        .tracking(-34 * 0.04)
                        .foregroundStyle(NirColor.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                }
                if let meta {
                    // One factual line (a month, a count, a state), never a
                    // tagline: the page's own content says what it is for.
                    Text(meta)
                        .font(.ui(15, relativeTo: .subheadline))
                        .foregroundStyle(NirColor.dim2)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

// MARK: - Section head

/// The web's `SectionHead`: an h3 in Bricolage 800 with an optional caption on
/// the right ("Where your income goes" ... "Tap a bucket to filter"). More
/// space above a heading than below it: give the section 32pt above.
struct KitSectionHead<Trailing: View>: View {
    let title: Text
    var caption: String?
    @ViewBuilder var trailing: Trailing

    init(_ title: LocalizedStringKey, caption: String? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = Text(title)
        self.caption = caption
        self.trailing = trailing()
    }

    init(verbatim title: String, caption: String? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = Text(verbatim: title)
        self.caption = caption
        self.trailing = trailing()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                heading
                Spacer(minLength: 8)
                side
            }
            VStack(alignment: .leading, spacing: 4) {
                heading
                side
            }
        }
    }

    private var heading: some View {
        title
            .nirType(NirType.h3)
            .foregroundStyle(NirColor.ink)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var side: some View {
        HStack(spacing: 10) {
            if let caption {
                Text(caption)
                    .font(.ui(13.5, relativeTo: .footnote))
                    .foregroundStyle(NirColor.dim2)
            }
            trailing
        }
    }
}

/// A panel's own title (`PanelHeader`): Bricolage 20 with a right-aligned meta.
struct KitPanelTitle: View {
    let title: Text
    var meta: String?

    init(_ title: LocalizedStringKey, meta: String? = nil) {
        self.title = Text(title)
        self.meta = meta
    }

    init(verbatim title: String, meta: String? = nil) {
        self.title = Text(verbatim: title)
        self.meta = meta
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            title
                .nirType(NirType.h4)
                .foregroundStyle(NirColor.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let meta {
                Text(meta)
                    .font(.ui(13.5, relativeTo: .footnote))
                    .foregroundStyle(NirColor.dim2)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Data caption

/// Geist Mono caps (`text-micro`): a unit or column caption NEXT TO a figure
/// ("OF 31", "86% USED", "A MONTH"). Never above a heading, never a sentence.
struct KitDataCaption: View {
    let text: String
    var tone: Color = NirColor.dim

    init(_ text: String, tone: Color = NirColor.dim) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        Text(text)
            .nirType(NirType.dataCaption)
            .foregroundStyle(tone)
            .lineLimit(1)
    }
}

// MARK: - Money

// MARK: - Figure strip

/// The web's figure strip (EarnedPerDay's `dl`, Budgets' answer card): a
/// hairline on top, then two to four columns, each a caption over a mono
/// figure, split by vertical hairlines. Wraps to rows at accessibility sizes.
struct KitFigureStrip: View {
    struct Item: Identifiable {
        var id: String { label }
        let label: String
        let value: String
        var tone: Color = NirColor.ink
        var note: String?
    }

    let items: [Item]

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(NirColor.rule).frame(height: 1)
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(items) { cell($0) }
                }
                .padding(.top, 12)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        if i > 0 {
                            Rectangle().fill(NirColor.rule).frame(width: 1)
                                .padding(.trailing, 12)
                        }
                        cell(item).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            }
        }
    }

    private func cell(_ item: Item) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.label)
                .font(.ui(12.5, relativeTo: .caption))
                .foregroundStyle(NirColor.dim2)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.value)
                .font(.figure(KitFigure.tile, relativeTo: .title3))
                .tracking(-KitFigure.tile * 0.02)
                .foregroundStyle(item.tone)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let note = item.note {
                Text(note)
                    .font(.ui(12.5, relativeTo: .caption))
                    .foregroundStyle(NirColor.dim2)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Footnote

/// The honest one-line caveat at the foot of a panel (`PanelFooter`).
struct KitFootnote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(NirColor.rule).frame(height: 1)
            Text(text)
                .font(.ui(13, relativeTo: .footnote))
                .foregroundStyle(NirColor.dim2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Field label

/// The label above a form control ("Email", "Import into"): Geist 600 at 13.5
/// in ink, sentence case. Mono caps are for captions beside figures only.
struct KitFieldLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.ui(13.5, .uiStrong, relativeTo: .footnote))
            .foregroundStyle(NirColor.ink)
            .accessibilityAddTraits(.isHeader)
    }
}
