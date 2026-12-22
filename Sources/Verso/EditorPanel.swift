import SwiftUI
import TextCatalogKit

/// The text being edited: English, its translation, what to correct, and how it was translated elsewhere.
struct EditorPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let row = model.current {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    EditorHeader(row: row)
                    english(row)
                    translation(row)
                    ProblemList(row: row)
                    SuggestionList()
                }
                .padding(Space.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if model.selection.count > 1 {
            ContentUnavailableView {
                Label("\(model.selection.count) texts selected", systemImage: "checklist")
            } description: {
                if model.fixable.isEmpty { Text("Select one text to edit it.") } else { Text("\(model.fixable.count) have punctuation to correct.") }
            } actions: {
                if !model.fixable.isEmpty { Button("Fix Punctuation") { model.fixPunctuation() } }
            }
        } else if model.filter == .punctuation, !model.visible.isEmpty {
            ContentUnavailableView("Select texts to correct", systemImage: "checklist", description: Text("⌘A selects every text in the list. Then choose Fix Punctuation. Undo puts them back."))
        } else {
            ContentUnavailableView("Select a text", systemImage: "text.cursor", description: Text("Press Return to edit it, then ⌘Return to save it and go to the next one."))
        }
    }

    private func english(_ row: TextRow) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("English").font(.caption).foregroundStyle(.secondary)
            Text(verbatim: row.english)
                .font(.system(size: 15))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func translation(_ row: TextRow) -> some View {
        @Bindable var model = model
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text(verbatim: AppModel.name(of: model.language))
                Spacer()
                if model.isDraftChanged { Text("Not saved yet") }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            TranslationEditor(text: $model.draft, isEditable: !row.isReadOnly, language: model.language, focus: model.editorFocus) { model.revertDraft() }
                .frame(height: min(260, max(88, CGFloat(row.english.count) / 40 * 22 + 44)))
                .background(.background.secondary, in: shape)
                .overlay(shape.strokeBorder(.separator, lineWidth: 1))
            if let generator = row.generator {
                Label("\(generator) writes this file. Edit the file it reads instead.", systemImage: "lock")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: Space.sm) {
                    Spacer(minLength: 0)
                    Button("Revert") { model.revertDraft() }
                        .disabled(!model.isDraftChanged)
                    Button("Save and Next") { model.saveAndNext() }
                        .buttonStyle(.borderedProminent)
                        .help("Save this text and go to the next one (⌘Return)")
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Space.xs)
            }
        }
    }
}

private struct EditorHeader: View {
    @Environment(AppModel.self) private var model
    let row: TextRow

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(verbatim: row.id.key)
                .font(.callout.monospaced())
                .lineLimit(2)
                .truncationMode(.tail)
                .textSelection(.enabled)
            HStack(spacing: Space.sm) {
                if !row.variationName.isEmpty { Tag(text: row.variationName, symbol: "number") }
                Text(verbatim: row.project.name + " · " + (model.library.records[row.id.file]?.shortPath ?? ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.id.file)
            }
            if let comment = row.comment {
                Text(verbatim: comment)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// What the checks found, about the translation as it is saved.
private struct ProblemList: View {
    @Environment(AppModel.self) private var model
    let row: TextRow

    var body: some View {
        let shown = row.problems.subtracting(.missing)
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: Space.sm) {
                if shown.contains(.placeholders) {
                    note("exclamationmark.triangle.fill", .red, placeholders)
                }
                if shown.contains(.punctuation) {
                    note("textformat.abc.dottedunderline", .orange, punctuation) {
                        if !row.isReadOnly { Button("Fix") { model.fixPunctuation() }.help("Correct the punctuation (⇧⌘P)") }
                    }
                }
                if shown.contains(.review) {
                    note("eye", .blue, String(localized: "Marked to review. Saving a change marks it translated."))
                }
                if shown.contains(.versions) {
                    note("square.on.square", .secondary, String(localized: "Translated in other ways elsewhere: see below.")) {
                        Button("All Fine") { model.acceptVersions() }
                            .help("Stop showing the different versions of this English text")
                    }
                }
            }
            .controlSize(.small)
        }
    }

    private func note(_ symbol: String, _ color: Color, _ text: String, @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 16)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            action()
        }
    }

    private var placeholders: String {
        func names(_ needs: [String]) -> String {
            needs.map { need in
                guard let colon = need.firstIndex(of: ":"), need.first?.isNumber == true else { return need }
                return "%" + need[need.index(after: colon)...]
            }.joined(separator: ", ")
        }
        if row.extra.isEmpty { return String(localized: "Missing from the translation: \(names(row.lost))") }
        if row.lost.isEmpty { return String(localized: "Not in the English: \(names(row.extra))") }
        return String(localized: "The parts to fill in don’t match the English, or aren’t in the same order.")
    }

    private var punctuation: String {
        var found: [String] = []
        if row.punctuation.contains(.plainSpace) { found.append(String(localized: "a space where the line could break")) }
        if row.punctuation.contains(.missingSpace) { found.append(String(localized: "a missing no-break space")) }
        if row.punctuation.contains(.straightApostrophe) { found.append(String(localized: "a straight apostrophe")) }
        if row.punctuation.contains(.threeDots) { found.append(String(localized: "three dots instead of …")) }
        if row.punctuation.contains(.englishQuotes) { found.append(String(localized: "quotes other than « »")) }
        let list = found.formatted(.list(type: .and).locale(.app))
        return list.prefix(1).uppercased() + list.dropFirst() + "."
    }
}

private struct SuggestionList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.suggestions.isEmpty {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Your Translations").font(.headline)
                ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { index, suggestion in
                    SuggestionRow(index: index, suggestion: suggestion)
                }
            }
        }
    }
}

private struct SuggestionRow: View {
    @Environment(AppModel.self) private var model
    let index: Int
    let suggestion: TranslationMemory.Suggestion
    @State private var isHovered = false

    var body: some View {
        Button { model.use(index) } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: suggestion.translation)
                        .lineLimit(4)
                    if suggestion.score < 1 {
                        Text(verbatim: suggestion.english)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Text(verbatim: source)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if index < 3 {
                    Text(verbatim: "⌘\(index + 1)")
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

    private var source: String {
        let projects = suggestion.projects.prefix(3).joined(separator: ", ") + (suggestion.projects.count > 3 ? " +\(suggestion.projects.count - 3)" : "")
        let closeness = suggestion.score < 1 ? suggestion.score.formatted(.percent.precision(.fractionLength(0)).locale(.app)) + " · " : ""
        return closeness + projects + (suggestion.count > 1 ? " · \(suggestion.count) ×" : "")
    }
}
