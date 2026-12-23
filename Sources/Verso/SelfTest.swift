import AppKit
import AppTestKit
import FileKit
import TextCatalogKit

/// The app's real functions on two sample projects in /tmp (tools/selftest.sh). Add a check for every story with logic.
extension SelfTest {
    static func runIfRequested(model: AppModel) {
        run(refusal: "set APP_STORE to a file in /tmp so the test never touches real projects") {
            await SeedData.fill(model)
            @MainActor func row(_ key: String) -> TextRow? { model.library.rows.first { $0.id.key == key } }
            @MainActor func pick(_ key: String) { if let row = row(key) { model.select([row.id]) } }
            func disk(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }

            // S-001
            guard check("a folder of projects adds each one", model.projects.map(\.name) == ["Harbor", "Lighthouse"], "\(model.projects)") else { return }
            check("every text is listed", model.library.rows.count == 16 && model.visible.count == 16, "\(model.library.rows.count)")
            let again = AppModel(store: Store.url, log: model.log)
            check("the projects are still there after a restart", again.projects == model.projects)

            // S-020
            let harbor = model.projects[0].path
            check("each project says how much is translated", model.translated[harbor] == Completion(done: 9, total: 10) && model.completion == Completion(done: 14, total: 16), "\(model.translated)")
            check("every project was counted while reading", model.projectsRead == 2, "\(model.projectsRead)")
            pick("Add a boat")
            model.draft = "Ajouter un bateau"
            model.saveDraft()
            model.sidebar = .project(harbor)
            model.search = "zzz"
            check("a saved translation completes its project, whatever the search", model.scopeCompletion.isComplete && model.visible.isEmpty, "\(model.scopeCompletion)")
            model.search = ""
            model.sidebar = .all
            model.undo()
            check("undo takes it back", model.translated[harbor]?.percent == 90 && disk(SeedData.catalog) == SeedData.harbor)

            // S-021
            pick("Cancel")
            model.toggleVerified()
            check("a text is verified", row("Cancel")?.isVerified == true && model.translated[harbor]?.verified == 1 && disk(SeedData.catalog) == SeedData.harbor)
            let kept = (try? JSONFile<SavedState>(Store.url).load(or: SavedState())) ?? SavedState()
            let reread = await Library.load(model.projects, saved: kept)
            check("the tick is still there after a restart", reread.rows.filter(\.isVerified).map(\.id.key) == ["Cancel"])
            model.draft = "Abandonner"
            model.saveDraft()
            check("a changed text is no longer verified", row("Cancel")?.isVerified == false)
            model.undo()
            check("undo brings its tick back", row("Cancel")?.isVerified == true)
            model.undo()
            check("one more undo takes the tick away", row("Cancel")?.isVerified == false)
            model.sidebar = .project(harbor)
            model.verifyAll()
            check("Verify All leaves what has something to correct or review", model.library.rows.allSatisfy { $0.isVerified == ($0.project.path == harbor && !$0.value.isEmpty && $0.problems.isEmpty) }
                  && model.translated[harbor]?.verified ?? 0 > 0 && model.scopeVerifiable == 0, "\(model.translated)")
            model.undo()
            check("one undo takes Verify All back", model.completion.verified == 0)
            pick("Harbor master")
            model.toggleVerified()
            check("verifying a text to review marks it translated in its catalog", row("Harbor master")?.isVerified == true && !disk(SeedData.catalog).contains("needs_review"))
            model.undo()
            check("one undo takes both back", row("Harbor master")?.isVerified == false && disk(SeedData.catalog) == SeedData.harbor)
            pick("Add a boat")
            model.draft = "Ajouter un bateau"
            model.verifyAndNext()
            check("Verify and Go to Next saves what was typed", row("Add a boat")?.isVerified == true && model.current?.id.key == "Cancel" && disk(SeedData.catalog).contains("Ajouter un bateau"))
            model.setVerified(true, model.scopeRows.map(\.id))
            check("a project ends complete and verified", model.scopeCompletion.isVerified && !model.completion.isVerified, "\(model.translated)")
            while model.canUndo { model.undo() }
            check("and undo goes back to the start", model.completion.verified == 0 && disk(SeedData.catalog) == SeedData.harbor)
            model.sidebar = .all
            @MainActor func boxes(_ view: NSView?) -> [NSButton] {
                if let button = view as? NSButton { return [button] }
                return view?.subviews.flatMap { boxes($0) } ?? []
            }
            @MainActor func table(_ view: NSView?) -> NSTableView? {
                if let table = view as? NSTableView { return table }
                for child in view?.subviews ?? [] { if let found = table(child) { return found } }
                return nil
            }
            try? await Task.sleep(for: .milliseconds(300))
            let list = table(WindowShot.mainWindow()?.contentView)
            let line = model.visible.firstIndex { model.library.rows[$0].id.key == "Open the log" } ?? 0
            boxes(list?.view(atColumn: 0, row: line, makeIfNecessary: true)).first?.performClick(nil)
            check("clicking a line's box verifies that line only", model.library.rows.filter(\.isVerified).map(\.id.key) == ["Open the log"])
            try? await Task.sleep(for: .milliseconds(300))
            boxes(list?.view(atColumn: 0, row: line, makeIfNecessary: true)).first?.performClick(nil)
            check("clicking it again takes the tick away", model.completion.verified == 0)
            while model.canUndo { model.undo() }

            // S-019
            func link(_ folder: URL) -> URL {
                var link = URLComponents(string: "verso://project")!
                link.queryItems = [URLQueryItem(name: "path", value: folder.path(percentEncoded: false))]
                return link.url!
            }
            let lighthouse = model.projects[1]
            model.search = "boat"
            model.open(link: link(lighthouse.url))
            check("a link shows its project's texts", model.sidebar == .project(lighthouse.path) && model.search.isEmpty && !model.visible.isEmpty && model.folderToAdd == nil)
            let other = Store.url.deletingLastPathComponent()
            model.sidebar = .all
            model.open(link: URL(string: "verso://project?path=/tmp/no-such-project")!)
            check("a link to a folder that's gone says so", model.notice != nil && model.sidebar == .all)
            model.notice = nil
            let unlisted = other.appending(path: "Verso-unlisted \(UUID().uuidString)", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: unlisted, withIntermediateDirectories: true)
            model.open(link: link(unlisted))
            check("a link to a new project asks first", model.folderToAdd?.lastPathComponent == unlisted.lastPathComponent && model.projects.count == 2)
            model.folderToAdd = nil
            try? FileManager.default.removeItem(at: unlisted)
            check("other links are left alone", ProjectLink.folder(in: URL(string: "https://example.com/project?path=/tmp")!) == nil && ProjectLink.folder(in: URL(string: "verso://project")!) == nil)

            // S-002, S-004
            pick("Add a boat")
            model.draft = "Ajouter un bateau"
            model.saveAndNext()
            check("saving goes to the next text", model.current?.id.key == "Cancel", model.current?.id.key ?? "none")
            check("the file has the new text", disk(SeedData.catalog).contains("\"value\" : \"Ajouter un bateau\""))
            model.undo()
            check("undo puts the file back exactly", disk(SeedData.catalog) == SeedData.harbor)
            check("undo selects the text", model.current?.id.key == "Add a boat" && model.draft.isEmpty)
            model.redo()
            check("redo saves it again", row("Add a boat")?.value == "Ajouter un bateau")
            model.undo()

            pick("MENU_DONE")
            model.draft = "Terminé"
            pick("MENU_CANCEL")
            check("selecting another text saves the one being edited", disk(SeedData.table) == SeedData.lighthouse.replacingOccurrences(of: "MENU_DONE,Done,OK", with: "MENU_DONE,Done,Terminé"))
            check("the same translation everywhere is no longer several versions", row("Done")?.problems.contains(.versions) == false)
            model.undo()

            // A file another app changed
            let changed = SeedData.lighthouse.replacingOccurrences(of: "Annuler", with: "Abandonner")
            pick("MENU_CANCEL")
            model.draft = "Fermer"
            try? Data(changed.utf8).write(to: SeedData.table)
            model.saveDraft()
            check("a text changed in its file asks first", model.conflict?.theirs == "Abandonner" && disk(SeedData.table) == changed)
            if let conflict = model.conflict { model.resolve(conflict, keepMine: true) }
            check("Keep Mine then saves it", disk(SeedData.table).contains("MENU_CANCEL,Cancel,Fermer"))
            pick("LAMP_LIT")
            model.draft = "Allumée."
            try? Data((disk(SeedData.table) + "NEW,New,Nouveau\n").utf8).write(to: SeedData.table)
            model.saveDraft()
            check("a change elsewhere in the file is kept", model.conflict == nil && disk(SeedData.table).contains("NEW,New,Nouveau") && disk(SeedData.table).contains("LAMP_LIT,\"The lamp is lit, keeper.\",\"Allumée.\""))
            check("its new text shows in the list", row("NEW") != nil && model.visible.count == 17, "\(model.visible.count)")
            await SeedData.fill(model)
            await model.load()

            // S-005
            model.search = "aujourd’hui"
            check("search takes ’ for '", model.visible.count == 1, "\(model.visible.count)")
            model.search = "MAREES"
            check("search ignores case and accents", model.visible.count == 1)
            model.search = ""
            let found = model.matches(for: Replacement(find: "journal", with: "registre"))
            check("replace finds texts in every project", found.count == 2, "\(found.count)")
            model.replace(found)
            check("replace changes both files", disk(SeedData.catalog).contains("Ouvrir le registre") && disk(SeedData.table).contains("Ouvrir le registre de bord"))
            model.undo()
            check("one undo puts both back", disk(SeedData.catalog) == SeedData.harbor && disk(SeedData.table) == SeedData.lighthouse)

            // S-006
            pick("ASK_SAVE")
            check("a similar text is suggested", model.suggestions.first?.translation == "Enregistrer les modifications ?", "\(model.suggestions)")
            model.use(0)
            check("a suggestion comes with its spaces corrected, not saved yet", model.draft == "Enregistrer les modifications\u{202F}?" && disk(SeedData.table) == SeedData.lighthouse)
            model.revertDraft()

            // S-007
            check("the checks find each problem", model.counts[.missing] == 2 && model.counts[.review] == 1 && model.counts[.punctuation] == 3
                  && model.counts[.placeholders] == 1 && model.counts[.versions] == 2, "\(model.counts)")
            model.filter = .punctuation
            model.select(Set(model.visible.prefix(2).map { model.library.rows[$0].id }))
            model.fixPunctuation()
            check("Fix Punctuation changes the selected texts", model.counts[.punctuation] == 1, "\(model.counts)")
            check("and only their bytes", disk(SeedData.catalog).components(separatedBy: "\n").count == SeedData.harbor.components(separatedBy: "\n").count
                  && zip(disk(SeedData.catalog).components(separatedBy: "\n"), SeedData.harbor.components(separatedBy: "\n")).filter { $0 != $1 }.count == 2)
            model.undo()
            check("one undo puts them back", disk(SeedData.catalog) == SeedData.harbor)
            model.filter = .all
            pick("Done")
            model.acceptVersions()
            check("All Fine stops showing the versions", model.counts[.versions] == 0, "\(model.counts)")

            await assist(model)
            await speed(model)
            await formats(model)
            await agent(model)
        }
    }

    /// S-003: 20,000 lines.
    private static func speed(_ model: AppModel) async {
        let entries = (0..<20_000).map { SeedData.entry("Text number \($0) of the harbor", "Texte numéro \($0) du port") }
        let big = "{\n  \"sourceLanguage\" : \"en\",\n  \"strings\" : {\n" + entries.joined(separator: ",\n") + "\n  },\n  \"version\" : \"1.0\"\n}\n"
        try? Data(big.utf8).write(to: SeedData.catalog)
        let clock = ContinuousClock()
        let load = await clock.measure { await model.load() }
        let search = clock.measure { model.search = "19999" }
        check("search finds one text in 20,000", model.visible.count == 1)
        let clear = clock.measure { model.search = "" }
        let pick = clock.measure { model.select([model.library.rows[500].id]) }
        model.draft = "Autre"
        let save = clock.measure { model.saveDraft() }
        let verify = clock.measure { model.verifyAll() }
        check("Verify All takes 20,000 texts", model.completion.verified >= 19_000, "\(model.completion)")
        let tick = clock.measure { model.toggleVerified() }
        let term = clock.measure { model.keep(Term(english: "harbor", translation: "havre", language: "fr")) }
        check("a new term is looked for in every text", model.counts[.terms] ?? 0 >= 19_999, "\(model.counts)")
        let times = "read \(load), search \(search), clear \(clear), select \(pick), save \(save), verify all \(verify), tick \(tick), term \(term)"
        print("TIME", times)
        check("20,000 texts: a search, a selection and a save stay under a quarter of a second", [search, clear, pick, save, tick].allSatisfy { $0 < .milliseconds(250) }, times)
    }
}
