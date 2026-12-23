import SwiftUI
import TextCatalogKit

extension Completion {
    /// "87%", or "87 %" in French.
    var percentText: String { (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)).locale(.app)) }
    var translatedText: String { String(localized: "\(done) of \(total) translated") }
    var verifiedText: String { String(localized: "\(verified) of \(total) verified") }
    var summary: String { isVerified ? String(localized: "Translated and verified") : translatedText + "\n" + verifiedText }
}

/// A project's ring in the sidebar: it fills as texts are translated, turns into a check mark, then into a seal once all are verified.
struct CompletionRing: View {
    @Environment(\.backgroundProminence) private var prominence
    let completion: Completion

    var body: some View {
        let style = prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.accent)
        ZStack {
            if completion.isVerified {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(style)
            } else if completion.isComplete {
                Image(systemName: "checkmark.circle").foregroundStyle(style)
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

/// Under the list: how much of the project shown, or of all of them, is translated (light) and verified (full color).
struct CompletionBar: View {
    @Environment(AppModel.self) private var model
    let completion: Completion

    var body: some View {
        HStack(spacing: Space.md) {
            HStack(spacing: Space.md) {
                track.accessibilityHidden(true)
                Text(verbatim: completion.percentText)
                if completion.isVerified {
                    Label("Translated and verified", systemImage: "checkmark.seal.fill").foregroundStyle(Palette.accentText)
                } else {
                    Text(verbatim: completion.translatedText).foregroundStyle(.secondary)
                    Text(verbatim: completion.verifiedText).foregroundStyle(.secondary)
                }
            }
            .help("Light: translated. Full color: verified. Whatever the filter or the search.")
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if model.scopeVerifiable > 0 {
                Button("Verify All…") { model.asksToVerifyAll = true }
                    .controlSize(.small)
                    .help("Tick every translation that has nothing to correct or review")
            }
        }
        .font(.callout)
        .monospacedDigit()
        .lineLimit(1)
        .frame(minHeight: Space.xl)  // the same height with and without the button
        .padding(.horizontal, Space.margin)
        .padding(.vertical, Space.sm)
    }

    /// The system's bar shows one value; this one shows two.
    private var track: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(Palette.accent.opacity(0.4)).frame(width: area.size.width * completion.fraction)
                Capsule().fill(Palette.accent).frame(width: area.size.width * completion.verifiedFraction)
            }
        }
        .frame(minWidth: 80, maxWidth: 240)
        .frame(height: Space.sm)
    }
}
