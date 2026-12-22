import SwiftUI
import TextCatalogKit

/// Find and replace in the translations, with each text shown before and after.
struct ReplaceSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var replacement: Replacement
    @State private var matches: [AppModel.ReplaceMatch] = []
    @State private var excluded: Set<TextID> = []

    init(replacement: Replacement = SnapshotSamples.replacement ?? Replacement(find: "", with: "")) {
        _replacement = State(initialValue: replacement)
    }

    private var chosen: [AppModel.ReplaceMatch] { matches.filter { !excluded.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Find and Replace").font(.title2.weight(.semibold))
                Text("In the \(AppModel.name(of: model.language)) of \(model.scopeName). Keys, English and placeholders never change.")
                    .foregroundStyle(.secondary)
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.md, verticalSpacing: Space.sm) {
                GridRow {
                    Text("Find").gridColumnAlignment(.trailing)
                    TextField("Find", text: $replacement.find, prompt: Text("Word or words")).labelsHidden()
                }
                GridRow {
                    Text("Replace With")
                    TextField("Replace With", text: $replacement.with, prompt: Text("Nothing: the word is removed")).labelsHidden()
                }
                GridRow {
                    Text(verbatim: "")
                    HStack(spacing: Space.lg) {
                        Toggle("Match case", isOn: $replacement.matchesCase)
                        Toggle("Whole words", isOn: $replacement.wholeWords)
                    }
                }
            }
            .textFieldStyle(.roundedBorder)
            preview
            HStack {
                if matches.count > chosen.count { Text("\(matches.count - chosen.count) left out").foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Replace in \(chosen.count) Texts") {
                    model.replace(chosen)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        }
        .padding(Space.margin)
        .frame(width: 640, height: 560)
        .task(id: replacement) {
            // Waits for a pause in the typing.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            matches = model.matches(for: replacement)
            excluded = []
        }
    }

    @ViewBuilder
    private var preview: some View {
        if matches.isEmpty {
            ContentUnavailableView(replacement.find.isEmpty ? "Type a word to find" : "Not found", systemImage: "magnifyingglass")
                .frame(maxHeight: .infinity)
        } else {
            List(matches) { match in
                Toggle(isOn: Binding(get: { !excluded.contains(match.id) }, set: { if $0 { excluded.remove(match.id) } else { excluded.insert(match.id) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: match.row.value).foregroundStyle(.secondary).lineLimit(2)
                        Text(verbatim: match.after).lineLimit(2)
                        if model.showsProjects { Text(verbatim: match.row.project.name).font(.caption).foregroundStyle(.tertiary) }
                    }
                }
                .toggleStyle(.checkbox)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
        }
    }
}
