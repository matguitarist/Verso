import AgentKit
import Foundation

/// Runs a command (verso check, verso text list…) when there is one after the app's name, else opens the app.
@main
enum Main {
    static func main() {
        if let code = Agent.app.runIfRequested() { exit(code) }
        VersoApp.main()
    }
}
