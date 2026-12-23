import SwiftUI
import TextCatalogKit

extension Completion {
    /// "87%", or "87 %" in French.
    var percentText: String { (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)).locale(.app)) }
    var summary: String { String(localized: "\(done) of \(total) translated") }
}

/// A project's ring in the sidebar: it fills as texts are translated, then turns into a check mark.
struct CompletionRing: View {
    @Environment(\.backgroundProminence) private var prominence
    let completion: Completion

    var body: some View {
        let style = prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.accent)
        ZStack {
            if completion.isComplete {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(style)
            } else {
                Circle().stroke(.quaternary, lineWidth: 2)
                Circle().trim(from: 0, to: completion.fraction)
                    .stroke(style, lineWidth: 2)  // flat ends: round ones would hide the last few percent
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: Space.lg, height: Space.lg)
        .accessibilityHidden(true)
    }
}

/// Under the list: how much of the project shown, or of all of them, is translated.
struct CompletionBar: View {
    let completion: Completion

    var body: some View {
        HStack(spacing: Space.md) {
            ProgressView(value: completion.fraction)
                .tint(Palette.accent)
                .frame(maxWidth: 240)
                .accessibilityHidden(true)
            Text(verbatim: completion.percentText)
            Text(verbatim: completion.summary)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .font(.callout)
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, Space.margin)
        .padding(.vertical, Space.sm)
        .help("Texts that have a translation, whatever the filter or the search")
        .accessibilityElement(children: .combine)
    }
}
