import AgentKit
import AppTestKit
import Foundation

// The command line and the MCP server come from AgentKit: one list of commands (AgentCommands.swift). They run inside
// the app, on the main actor, through the same functions as the window, so the window follows and Undo works.

typealias AgentCommand = AgentKit.AgentCommand<AppModel>

enum Agent {
    static let app = AgentApp<AppModel>(
        name: "Verso", command: "verso", tagline: "read, check and fix the texts of your projects.",
        commands: AgentCommands.all,
        // Only a test run in /tmp may move the socket.
        socket: AgentSocket(path: AgentSocket.standardPath(folder: .applicationSupportDirectory.appending(path: "Verso", directoryHint: .isDirectory),
                                                           allowsOverrides: TestRun.isTestRun()),
                            appName: "Verso", allowsTestCopies: TestRun.isTestRun()),
        verbs: [.init(name: "check", summary: "Check a project's files without the app: exits 1 when a text breaks a rule.") { words in
            // The command line runs on the main thread, before any app.
            MainActor.assumeIsolated { CheckCommand.run(words, json: CommandLine.arguments.contains("--json")) }
        }],
        leadingKeys: ["key", "form", "project", "name", "english", "translation"],
        listKeys: ["items"])

    static var model: AppModel?

    static let router = AgentRouter(app: app, model: { model }) { _, model in
        guard isAllowed else { throw AgentError.turnedOff("Turn on “Let commands and agents use Verso” in Verso, Settings, General") }
        guard model.hasLoaded, !model.isLoading else { throw AgentError.unavailable("Verso is still reading the projects. Try again in a moment") }
        model.checkFiles()
    }

    private static let allowedKey = "agentAccess"
    /// Off until the person turns it on. A test run never reads or changes the real choice.
    static var isAllowed = Store.isOverridden || UserDefaults.standard.bool(forKey: allowedKey) {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(isAllowed, forKey: allowedKey) } }
    }

    /// Once the projects are read, so the first command finds them.
    static func start(_ model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        router.listen()
    }
}
