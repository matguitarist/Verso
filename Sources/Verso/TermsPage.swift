import SwiftUI
import TextCatalogKit

/// The words to translate always the same way.
struct TermsPage: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Set<Term.ID> = []

    var body: some View {
        Table(model.terms, selection: $selection) {
            TableColumn("English") { Text(verbatim: $0.english) }
            TableColumn(Text(verbatim: AppModel.name(of: model.language))) { term in
                if term.staysEnglish { Text("Stays in English").foregroundStyle(.secondary) } else { Text(verbatim: term.translation) }
            }
            TableColumn("Used In") { Text(verbatim: model.projectName($0.project)).foregroundStyle(.secondary) }
            TableColumn("Note") { Text(verbatim: $0.note).foregroundStyle(.secondary).help($0.note) }
        }
        .contextMenu(forSelectionType: Term.ID.self) { ids in
            if ids.count == 1 { Button("Edit Term…") { edit(ids) } }
            if !ids.isEmpty { Button("Delete") { model.removeTerms(ids) } }
        } primaryAction: { edit($0) }
        .onDeleteCommand { model.removeTerms(selection) }
        .overlay {
            if model.terms.isEmpty {
                ContentUnavailableView {
                    Label("No terms yet", systemImage: "character.book.closed")
                } description: {
                    Text("Choose how a word is always translated, or a name that stays in English. Verso suggests it while you type, tells Claude, and lists the texts that use another word.")
                } actions: {
                    Button("Add Term…") { model.newTerm() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Terms")
        .navigationSubtitle(Text("\(model.terms.count) terms"))
        .toolbar {
            ToolbarItem {
                Button("Add Term…", systemImage: "plus") { model.newTerm() }
                    .help("Add a word and its translation (⌘T)")
            }
        }
    }

    private func edit(_ ids: Set<Term.ID>) {
        if ids.count == 1 { model.termToEdit = model.terms.first { ids.contains($0.id) } }
    }
}

struct TermSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var term: Term

    private var isReady: Bool { term.english.contains(where: \.isLetter) && !term.forms.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("English", text: $term.english, prompt: Text("Word or words"))
                Toggle("Stays in English", isOn: $term.staysEnglish)
                if !term.staysEnglish {
                    TextField(text: $term.translation, prompt: Text("Word or words")) {
                        Text(verbatim: AppModel.name(of: term.language))
                        Text("Separate several right ones with commas, the best first.")
                    }
                }
                Picker("Used In", selection: $term.project) {
                    Text("All Projects").tag(String?.none)
                    Divider()
                    ForEach(model.projects) { Text(verbatim: $0.name).tag(String?.some($0.path)) }
                }
                TextField("Note", text: $term.note, prompt: Text("When to use it"))
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.keep(term)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isReady)
            }
            .padding([.horizontal, .bottom], Space.margin)
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// How a project speaks, for Claude.
struct ToneSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: Project
    @State private var tone = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Tone of \(project.name)").font(.title2.weight(.semibold))
                Text("Claude reads this note with each text of the project.")
                    .foregroundStyle(.secondary)
            }
            TextField("Tone", text: $tone, prompt: Text("A seafaring adventure. Warm, a little old-fashioned."), axis: .vertical)
                .labelsHidden()
                .lineLimit(4, reservesSpace: true)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.setTone(tone, of: project)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.margin)
        .frame(width: 480)
        .onAppear { tone = model.tone(of: project) }
    }
}
