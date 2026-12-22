import SwiftUI
import TextCatalogKit

/// The words that finish the one being typed. Always the same height, so nothing moves while typing.
struct WordStrip: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach(Array(model.completions.enumerated()), id: \.element) { index, word in
                Button { model.insert(word) } label: {
                    HStack(spacing: Space.xs) {
                        Text(verbatim: word)
                        if index == 0 { Image(systemName: "arrow.right.to.line").imageScale(.small).foregroundStyle(.secondary) }
                    }
                    .font(.callout)
                    .padding(.horizontal, Space.sm)
                    .frame(height: 24)
                    .background(.quaternary.opacity(0.6), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(index == 0 ? "Finish the word (Tab)" : "Finish the word")
                .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24, alignment: .leading)
        .clipped()
    }
}

/// Three versions from Claude, only when asked.
struct ClaudeSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Button("Ask Claude", systemImage: "sparkles") { model.askClaude() }
                    .help("Three versions of this text, each with its reason (⌘J)")
                Button("Shorter") { model.askClaude(.shorter) }
                    .help("Three shorter versions of the translation in the box")
                    .disabled(model.draft.isEmpty)
                Button("Clearer") { model.askClaude(.plainer) }
                    .help("Three plainer versions of the translation in the box")
                    .disabled(model.draft.isEmpty)
            }
            .controlSize(.small)
            .disabled(!model.canAskClaude)
            switch model.assistant.claude {
            case .none: EmptyView()
            case .working:
                HStack(spacing: Space.sm) {
                    ProgressView().controlSize(.small)
                    Text("Claude is writing…").foregroundStyle(.secondary)
                }
            case .versions(let versions):
                ForEach(Array(versions.enumerated()), id: \.element.text) { index, version in
                    SuggestionCard(text: version.text, details: [version.reason], shortcut: index + 5) { model.use(version.text) }
                }
            case .failed(let failure):
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                    Text(failure.localizedDescription).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if failure == .noKey || failure == .invalidKey {
                        Button("Settings…") {
                            model.settingsTab = .translation
                            openSettings()
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }
}

struct SuggestionList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.suggestions.isEmpty {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Your Translations").font(.headline)
                ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                    SuggestionCard(text: suggestion.translation, details: (suggestion.score < 1 ? [suggestion.english] : []) + [source(suggestion)],
                                   shortcut: index < 3 ? index + 1 : nil) { model.use(index) }
                }
            }
        }
    }

    private func source(_ suggestion: TranslationMemory.Suggestion) -> String {
        let projects = suggestion.projects.prefix(3).joined(separator: ", ") + (suggestion.projects.count > 3 ? " +\(suggestion.projects.count - 3)" : "")
        let closeness = suggestion.score < 1 ? suggestion.score.formatted(.percent.precision(.fractionLength(0)).locale(.app)) + " · " : ""
        return closeness + projects + (suggestion.count > 1 ? " · \(suggestion.count) ×" : "")
    }
}

struct AppleSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.assistant.apple {
        case .off: EmptyView()
        case .working:
            section { ProgressView().controlSize(.small) }
        case .needsDownload:
            section {
                Text("macOS translates on this Mac once the language is downloaded.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Download…") { model.assistant.askForDownload() }
                    .controlSize(.small)
            }
        case .answer(let text):
            section { SuggestionCard(text: text, details: [], shortcut: 4) { model.use(text) } }
        }
    }

    private func section(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Apple Translation").font(.headline)
            content()
        }
    }
}

/// A translation to put in the box with a click or ⌘ and its number.
private struct SuggestionCard: View {
    @Environment(AppModel.self) private var model
    let text: String
    let details: [String]
    let shortcut: Int?
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: text).lineLimit(6)
                    ForEach(details, id: \.self) { detail in
                        Text(verbatim: detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
                Spacer(minLength: 0)
                if let shortcut {
                    Text(verbatim: "⌘\(shortcut)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBackground(Radius.control, highlighted: isHovered)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.current?.isReadOnly != false)
        .onHover { isHovered = $0 }
        .help("Put this translation in the box")
    }
}
