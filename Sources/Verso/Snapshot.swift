import AppKit
import AppTestKit
import SwiftUI
import TextCatalogKit

/// What a sheet shows in a snapshot.
enum SnapshotSamples {
    static var replacement: Replacement?
}

/// Screenshot mode (tools/snap.sh): every page, state and Settings tab in light and dark.
/// APP_SNAPSHOT_PAGES=texts,suggestions,claude,words,terms,punctuation,several,project,translated,verified,complete,log,empty,replace,term,batch,review,settings limits them.
enum Snapshot {
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        guard let run = SnapshotRun.requested(layoutData: { GridProbes.shared.layoutData(window: $0) }) else { return }
        Task {
            await run.start()
            prepare(model)
            await run.shootPages(["texts", "suggestions", "claude", "words", "terms", "punctuation", "several", "project", "translated", "verified", "complete", "log", "empty"]) { name in
                while model.canUndo { model.undo() }
                model.sidebar = .all
                model.filter = .all
                model.select([])
                model.search = ""
                switch name {
                case "suggestions": select("ASK_SAVE", model)
                case "claude":
                    select("Add a boat", model)
                    model.askClaude()
                case "words":
                    select("Open the log", model)
                    model.draft = "Enr"
                    model.complete("Enr")
                case "terms": model.sidebar = .terms
                case "punctuation":
                    model.filter = .punctuation
                    select("Delete “%@”? This can’t be undone.", model)
                case "several":
                    model.filter = .versions
                    select("MENU_DONE", model)
                case "project":
                    model.sidebar = model.projects.first.map { .project($0.path) }
                    select("Choose a berth for %@", model)
                case "translated":
                    select("Add a boat", model)
                    model.draft = "Ajouter un bateau"
                    model.saveDraft()
                    model.sidebar = model.projects.first.map { .project($0.path) }
                case "verified", "complete":
                    select("Add a boat", model)
                    model.draft = "Ajouter un bateau"
                    model.saveDraft()
                    model.sidebar = model.projects.first.map { .project($0.path) }
                    model.setVerified(true, model.scopeRows.map(\.id))
                    if name == "verified" { model.sidebar = .all }
                    select("Cancel", model)
                case "log": model.sidebar = .log
                case "empty": model.search = "zzz"
                default: break
                }
            }
            while model.canUndo { model.undo() }
            model.search = ""
            model.sidebar = .all
            await run.shoot("replace", window: { WindowShot.mainWindow()?.attachedSheet }, show: {
                SnapshotSamples.replacement = Replacement(find: "Ouvrir", with: "Afficher")
                model.showReplace = true
            }, hide: { model.showReplace = false })
            await run.shoot("term", window: { WindowShot.mainWindow()?.attachedSheet }, show: { model.termToEdit = model.terms.first }, hide: { model.termToEdit = nil })
            let missing = model.library.rows.filter { $0.problems.contains(.missing) || $0.id.key == "Harbor master" }
            model.select(Set(missing.map(\.id)))
            await run.shoot("batch", window: { WindowShot.mainWindow()?.attachedSheet }, show: { model.prepareBatch() }, hide: { model.batch = nil })
            model.assistant.send = { request in
                let isSecond = String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("Save the changes")
                return (SeedData.claude(isSecond ? #"{"translations":[{"id":1,"text":"Enregistrer les modifications ?"}]}"#
                    : #"{"translations":[{"id":1,"text":"Ajouter un bateau"},{"id":2,"text":"Maître de port"}]}"#), 200)
            }
            await run.shoot("review", window: { WindowShot.mainWindow()?.attachedSheet }, show: {
                model.prepareBatch()
                if let batch = model.batch { model.start(batch) }
            }, hide: { model.batch = nil })
            await run.shootSettings(tabs: SettingsTab.allCases.map(\.rawValue), open: { openSettings() },
                                    select: { tab in if let tab = SettingsTab(rawValue: tab) { model.settingsTab = tab } })
            run.finish()
        }
    }

    /// Terms and answers made here: no network, no language to download.
    private static func prepare(_ model: AppModel) {
        model.keep(Term(english: "berth", translation: "poste, quai", language: "fr", note: "Where a boat is moored"))
        model.keep(Term(english: "log", translation: "journal de bord", language: "fr", project: model.projects.last?.path))
        model.keep(Term(english: "Harbor", language: "fr", staysEnglish: true))
        _ = model.assistant.saveKey("sample")
        model.assistant.appleStatus = { _ in .installed }
        model.assistant.appleTranslate = { text, _ in ["Save the changes?": "Sauvegarder les modifications ?", "Open the log": "Ouvrir le journal"][text] ?? "Ajouter un bateau" }
        model.assistant.send = { _ in (SeedData.claudeVersions, 200) }
    }

    private static func select(_ key: String, _ model: AppModel) {
        if let row = model.library.rows.first(where: { $0.id.key == key }) { model.select([row.id]) }
    }
}
