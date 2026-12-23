import AppKit
import AppTestKit
import LogKitUI
import SwiftUI
import TextCatalogKit

// Verso
//   Verso                        the app, on the person's projects
//   APP_STORE=<file> Verso       another list of projects, in /tmp (tests, snapshots, self-test)
//   APP_SEED=1 Verso             with APP_STORE: two sample projects, made in /tmp
//   APP_SNAPSHOT=<dir> Verso     save a PNG of every page and Settings tab in light and dark mode, then quit
//   Verso <command>              the command line (Agent.swift; build.sh links it as ~/.local/bin/verso)
//   Verso --selftest             run the self-test and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> Verso        run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 Verso             draw the 8 pt grid and the layout probes over the window

struct VersoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = Store.model

    var body: some Scene {
        Window("Verso", id: "main") {
            ContentView()
                .environment(model)
                .whatsNew(app: "Verso", repository: "matguitarist/Verso")
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 960, minHeight: 560)
        }
        .defaultSize(width: 1280, height: 800)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            StandardCommands(app: "Verso", repository: "matguitarist/Verso",
                             updates: AppUpdates(isAvailable: AppUpdater.shared.isAvailable) { AppUpdater.shared.checkForUpdates() },
                             help: .window(HelpWindowView.windowID),
                             log: .page { model.sidebar = .log }, logShortcut: KeyboardShortcut("l", modifiers: [.command, .option]))
            CommandGroup(replacing: .newItem) {
                Button("Add Project…") { model.addWithPanel() }
                    .keyboardShortcut("o")
                Button("Read Files Again") { Task { await model.load() } }
                    .keyboardShortcut("r")
                    .disabled(!model.hasProjects || model.isLoading)
            }
            CommandGroup(replacing: .undoRedo) { UndoButtons(model: model) }
            CommandGroup(after: .textEditing) {
                Button("Find and Replace…") { model.showReplace = true }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                    .disabled(!model.hasProjects)
            }
            CommandMenu("Text") { TextCommands(model: model) }
        }

        Window("Verso Help", id: HelpWindowView.windowID) {
            HelpWindowView(appName: "Verso", articles: Help.articles)
                .themed()
                .frame(minWidth: 640, minHeight: 420)
        }
        .defaultSize(width: 860, height: 600)
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

/// Undoes typing while the translation is being typed, and saved texts after.
private struct UndoButtons: View {
    let model: AppModel

    private var typing: UndoManager? { (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager }

    var body: some View {
        // Never disabled: what can be undone also depends on the field in use, which SwiftUI doesn't follow.
        Button("Undo") { if let typing, typing.canUndo { typing.undo() } else if model.canUndo { model.undo() } else { NSSound.beep() } }
            .keyboardShortcut("z")
        Button("Redo") { if let typing, typing.canRedo { typing.redo() } else if model.canRedo { model.redo() } else { NSSound.beep() } }
            .keyboardShortcut("z", modifiers: [.command, .shift])
    }
}

private struct TextCommands: View {
    let model: AppModel

    private var hasApple: Bool { if case .answer = model.assistant.apple { true } else { false } }
    private var versions: [Claude.Version] { if case .versions(let versions) = model.assistant.claude { versions } else { [] } }

    var body: some View {
        Button("Edit Translation") { model.focusEditor() }
            .keyboardShortcut("e")
            .disabled(model.current == nil)
        Button("Save and Go to Next") { model.saveAndNext() }
            .keyboardShortcut(.return)
            .disabled(model.current == nil)
        Button("Verify and Go to Next") { model.verifyAndNext() }
            .keyboardShortcut(.return, modifiers: [.command, .shift])
            .disabled(model.current == nil || model.draft.isEmpty)
        Divider()
        Button("Next Text") { model.move(by: 1) }
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            .disabled(model.visible.isEmpty)
        Button("Previous Text") { model.move(by: -1) }
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            .disabled(model.visible.isEmpty)
        Divider()
        ForEach(0..<3, id: \.self) { index in
            Button("Use Suggestion \(index + 1)") { model.use(index) }
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                .disabled(!model.suggestions.indices.contains(index) || model.current?.isReadOnly != false)
        }
        Button("Use Apple’s Translation") { if case .answer(let text) = model.assistant.apple { model.use(text) } }
            .keyboardShortcut("4")
            .disabled(!hasApple || model.current?.isReadOnly != false)
        ForEach(0..<3, id: \.self) { index in
            Button("Use Claude’s Version \(index + 1)") { model.use(versions[index].text) }
                .keyboardShortcut(KeyEquivalent(Character(String(index + 5))))
                .disabled(!versions.indices.contains(index) || model.current?.isReadOnly != false)
        }
        Divider()
        Button("Ask Claude") { model.askClaude() }
            .keyboardShortcut("j")
            .disabled(!model.canAskClaude)
        Button("Translate Selection with Claude…") { model.prepareBatch() }
            .keyboardShortcut("j", modifiers: [.command, .shift])
            .disabled(model.askable.isEmpty)
        Button("Add Term…") { model.newTerm() }
            .keyboardShortcut("t")
        Divider()
        Button(model.isSelectionVerified ? "Mark as Not Verified" : "Verify") { model.toggleVerified() }
            .keyboardShortcut("k")
            .disabled(model.tickable.isEmpty)
        Button("Verify All…") { model.asksToVerifyAll = true }
            .disabled(model.scopeVerifiable == 0 || model.sidebar == .terms || model.sidebar == .log)
        Button("Fix Punctuation") { model.fixPunctuation() }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(model.fixable.isEmpty)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet. Opened by macOS it is, or it stays behind for a command.
        NSApp.setActivationPolicy(.regular)
        if getppid() != 1 { NSApp.activate() }
        _ = AppUpdater.shared
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) { Store.model.saveDraft() }
}

/// Where the list of projects lives: ~/Library/Application Support/Verso/projects.json.
enum Store {
    static var isOverridden: Bool { TestRun.isTestRun() }

    /// APP_STORE in /tmp, or the real list. Exits with 1 when APP_STORE points anywhere else.
    static var url: URL {
        TestRun.store() ?? URL.applicationSupportDirectory.appending(path: "Verso", directoryHint: .isDirectory).appending(path: "projects.json")
    }

    static let model = AppModel(store: url, log: isOverridden ? LogStore(limit: 2000) : LogStore(fileURL: LogStore.defaultFileURL(app: "Verso")))
}
