import AppKit
import AppTestKit
import LogKitUI
import SwiftUI
import TextCatalogKit

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @State private var isDropping = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            ProjectSidebar()
        } detail: {
            detail
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.add(urls) }
            return true
        } isTargeted: { isDropping = $0 }
        .overlay { if isDropping { DropHint() } }
        .sheet(isPresented: $model.showReplace) {
            ReplaceSheet()
                .environment(model)
                .themed()
        }
        .sheet(item: $model.batch) { BatchSheet(batch: $0).environment(model).themed() }
        .sheet(item: $model.termToEdit) { TermSheet(term: $0).environment(model).themed() }
        .sheet(item: $model.projectForTone) { ToneSheet(project: $0).environment(model).themed() }
        .alert("Verso", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK") { model.notice = nil }
        } message: {
            Text(model.notice ?? "")
        }
        .alert("This text changed in its file", isPresented: Binding(get: { model.conflict != nil }, set: { if !$0 { model.conflict = nil } }), presenting: model.conflict) { conflict in
            Button("Keep Mine") { model.resolve(conflict, keepMine: true) }
            Button("Use the File’s", role: .cancel) { model.resolve(conflict, keepMine: false) }
        } message: { conflict in
            Text("Yours: \(conflict.mine)\n\nIn the file now: \(conflict.theirs)")
        }
        .confirmationDialog("Remove \(model.projectToRemove?.name ?? "") from the list?",
                            isPresented: Binding(get: { model.projectToRemove != nil }, set: { if !$0 { model.projectToRemove = nil } }), presenting: model.projectToRemove) { project in
            Button("Remove from List") { Task { await model.remove(project) } }
        } message: { _ in
            Text("The project and its files stay on your Mac.")
        }
        .alert("Add “\(model.folderToAdd?.lastPathComponent ?? "")” to Verso?",
               isPresented: Binding(get: { model.folderToAdd != nil }, set: { if !$0 { model.folderToAdd = nil } }), presenting: model.folderToAdd) { folder in
            Button("Add") { Task { await model.add([folder]) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This project isn’t in the list yet. Verso changes only the texts you edit.")
        }
        .onOpenURL { model.open(link: $0) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.checkFiles() }
        .task {
            if TestRun.isSeeded() { await SeedData.fill(model) } else { await model.load() }
            Agent.start(model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if model.sidebar == .log {
            LogViewer(model: model.logViewer)
                .navigationTitle("Log")
        } else if model.sidebar == .terms {
            TermsPage()
        } else if model.hasProjects {
            TextsPage()
        } else {
            ContentUnavailableView {
                Label("No projects yet", systemImage: "character.book.closed")
            } description: {
                Text("Add a project’s folder, or a folder that holds several. Verso finds their String Catalogs and Godot translation files, and changes only the texts you edit.")
            } actions: {
                Button("Add Project…") { model.addWithPanel() }
                    .buttonStyle(.borderedProminent)
            }
            .navigationTitle("Verso")
        }
    }
}

private struct DropHint: View {
    var body: some View {
        Label("Add to Verso", systemImage: "plus")
            .font(.title2)
            .padding(Space.xxl)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .allowsHitTesting(false)
    }
}

private struct ProjectSidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List(selection: $model.sidebar) {
            Label("All Projects", systemImage: "square.stack")
                .tag(SidebarItem.all)
                .help(model.completion.isEmpty ? "" : model.completion.summary)
            Section("Projects") {
                ForEach(model.projects) { project in
                    let completion = model.translated[project.path] ?? Completion()
                    Label {
                        Text(verbatim: project.name)
                    } icon: {
                        if completion.isEmpty { Image(systemName: "folder") } else { CompletionRing(completion: completion) }
                    }
                        .badge(model.toFix[project.path] ?? 0)
                        .tag(SidebarItem.project(project.path))
                        .help(completion.isEmpty ? project.path : completion.summary + "\n" + project.path)
                        .accessibilityValue(completion.isEmpty ? "" : completion.summary)
                        .contextMenu {
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([project.url]) }
                            Button("Tone…") { model.projectForTone = project }
                            Divider()
                            Button("Remove from List…") { model.projectToRemove = project }
                        }
                }
            }
            Section("Tools") {
                Label("Terms", systemImage: "character.book.closed")
                    .tag(SidebarItem.terms)
                Label("Log", systemImage: "list.bullet.rectangle")
                    .tag(SidebarItem.log)
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        .toolbar {
            ToolbarItem {
                Button("Add Project…", systemImage: "plus") { model.addWithPanel() }
                    .help("Add a project’s folder (⌘O)")
            }
        }
    }
}

/// The list of texts, its filters, and the text being edited beside it.
private struct TextsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            FilterBar()
            Divider()
            ZStack {
                TextTable(model: model)
                if model.visible.isEmpty { empty }
            }
            if !model.scopeCompletion.isEmpty {
                Divider()
                CompletionBar(completion: model.scopeCompletion)
            }
        }
        .inspector(isPresented: .constant(true)) {
            EditorPanel()
                .inspectorColumnWidth(min: 300, ideal: 360, max: 560)
        }
        .alert("Verify \(model.scopeVerifiable) texts?", isPresented: $model.asksToVerifyAll) {
            Button("Verify All") { model.verifyAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only translations with nothing to correct or review. The others keep their symbol, for you to verify one by one. Undo takes this back.")
        }
        .searchable(text: $model.search, prompt: Text("Search Keys and Texts"))
        .navigationTitle(model.scopeName)
        .navigationSubtitle(Text("\(model.visible.count) texts"))
        .toolbar {
            if model.library.languages.count > 1 {
                ToolbarItem {
                    Picker("Translation", selection: Binding(get: { model.language }, set: { model.setLanguage($0) })) {
                        ForEach(model.library.languages, id: \.self) { Text(verbatim: AppModel.name(of: $0)).tag($0) }
                    }
                    .help("The language to translate into")
                }
            }
            ToolbarItem {
                Button("Find and Replace…", systemImage: "arrow.left.arrow.right") { model.showReplace = true }
                    .help("Replace a word in many translations (⌥⌘F)")
            }
        }
    }

    @ViewBuilder
    private var empty: some View {
        if model.isLoading || !model.hasLoaded {
            if model.projects.count > 1 {
                ProgressView("Reading texts…", value: Double(min(model.projectsRead, model.projects.count)), total: Double(model.projects.count))
                    .frame(width: 240)
            } else {
                ProgressView("Reading texts…")
            }
        } else if !model.search.isEmpty {
            ContentUnavailableView.search(text: model.search)
        } else if model.filter == .all {
            ContentUnavailableView("No texts here", systemImage: "doc.text", description: Text("This project has no text for this language."))
        } else {
            ContentUnavailableView("Nothing to do here", systemImage: "checkmark.circle", description: Text(model.filter.help))
        }
    }
}

private struct FilterBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.sm) {
                ForEach(TextFilter.allCases.filter { $0 != .terms || !model.terms.isEmpty }) { filter in chip(filter).fixedSize() }
            }
            .padding(.horizontal, Space.margin)
            .padding(.vertical, Space.sm)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func chip(_ filter: TextFilter) -> some View {
        let isOn = model.filter == filter
        let count = model.counts[filter] ?? 0
        return Button { model.filter = filter } label: {
            HStack(spacing: Space.xs) {
                Text(filter.title)
                if filter != .all, count > 0 {
                    Text(count, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(isOn ? AnyShapeStyle(Palette.onAccent.opacity(0.8)) : AnyShapeStyle(.secondary))
                }
            }
            .font(.callout)
            .lineLimit(1)
            .foregroundStyle(isOn ? Palette.onAccent : .primary)
            .padding(.horizontal, Space.sm)
            .frame(height: 24)
            .background(isOn ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.quaternary.opacity(0.6)), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(filter.help)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
