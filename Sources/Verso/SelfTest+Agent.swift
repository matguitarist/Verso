import AgentKit
import AppTestKit
import Foundation
import TextCatalogKit

/// S-017 and S-018: the commands, through the router the socket uses, and the search in the code.
extension SelfTest {
    static func agent(_ model: AppModel) async {
        await SeedData.fill(model)
        func disk(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
        func call(_ command: String, _ args: [String: String] = [:]) -> (result: [String: Any], error: String?) {
            let reply = (try? JSONSerialization.jsonObject(with: Agent.router.handle(JSON.data(["command": command, "args": args])))) as? [String: Any] ?? [:]
            return (reply["result"] as? [String: Any] ?? [:], (reply["error"] as? [String: Any])?["code"] as? String)
        }
        Agent.start(model)
        Agent.isAllowed = false
        check("commands are refused until the person allows them", call("project list").error == "turned_off")
        Agent.isAllowed = true

        let missing = call("text list", ["project": "harbor", "problem": "missing"]).result["items"] as? [[String: Any]] ?? []
        check("text list finds what isn't translated", missing.map { $0["key"] as? String } == ["Add a boat"], "\(missing)")
        let set = call("text set", ["key": "Add a boat", "translation": "Ajouter l'autre : bateau"])
        check("text set corrects the punctuation and says to review", set.error == nil && disk(SeedData.catalog).contains("Ajouter l’autre\u{A0}: bateau")
              && model.library.rows.first { $0.id.key == "Add a boat" }?.problems.contains(.review) == true, "\(set)")
        check("the change shows in the window's list", model.library.rows.contains { $0.value == "Ajouter l’autre\u{A0}: bateau" })
        check("a lost placeholder is refused", call("text set", ["key": "%@ is ready", "translation": "Prêt"]).error == "invalid")
        check("an unknown key is not_found", call("text show", ["key": "Nothing"]).error == "not_found")
        model.undo()
        check("undo takes a command's change back", disk(SeedData.catalog) == SeedData.harbor)

        if let row = model.library.rows.first(where: { $0.id.key == "Open the log" }) {
            model.select([row.id])
            model.draft = "Ouvrir"
            check("a text being typed isn't replaced", call("text set", ["key": "Open the log", "translation": "Voir"]).error == "invalid" && model.draft == "Ouvrir")
            model.revertDraft()
        }
        let changed = SeedData.lighthouse.replacingOccurrences(of: "MENU_CANCEL,Cancel,Annuler", with: "MENU_CANCEL,Cancel,Quitter")
        try? Data(changed.utf8).write(to: SeedData.table)
        try? FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(5)], ofItemAtPath: SeedData.table.path)
        check("a command sees a file changed outside", call("text show", ["key": "MENU_CANCEL"]).result["translation"] as? String == "Quitter")

        check("text fix only reports without yes", call("text fix", ["project": "Harbor"]).result["count"] as? Int == 3 && disk(SeedData.catalog) == SeedData.harbor)
        check("text fix with yes corrects them", call("text fix", ["project": "Harbor", "yes": "true"]).error == nil && model.counts[.punctuation] == 0, "\(model.counts)")

        var output = ""
        check("verso check exits 1 when a text breaks a rule", CheckCommand.run([SeedData.folder.appending(path: "Harbor").path], json: false) { output += $0 + "\n" } == 1
              && output.contains("Add a boat: not translated"), output)
        check("and 0 when only other rules are asked", CheckCommand.run([SeedData.folder.appending(path: "Harbor").path, "--only", "punctuation"], json: false) { _ in } == 0)
        check("and 3 for a folder that isn't there", CheckCommand.run(["/tmp/verso-nothing"], json: true) { _ in } == 3)

        model.select([])
        if let row = model.library.rows.first(where: { $0.id.key == "Open the log" }) { model.select([row.id]) }
        for _ in 0..<40 where model.codeUses.state == .none { try? await Task.sleep(for: .milliseconds(50)) }
        guard case .found(let uses) = model.codeUses.state else { check("the code that uses a text is found", false); return }
        check("the code that uses a text is found", uses.map(\.line) == [4] && uses.first?.file.lastPathComponent == "BoatList.swift", "\(uses)")
    }
}
