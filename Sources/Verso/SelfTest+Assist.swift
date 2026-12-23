import AppKit
import AppTestKit
import Foundation
import TextCatalogKit

/// Terms, words, Apple Translation and Claude, with answers made here: no network, no language to download.
extension SelfTest {
    static func assist(_ model: AppModel) async {
        let assistant = model.assistant
        func pick(_ key: String) { model.select([]); if let row = model.library.rows.first(where: { $0.id.key == key }) { model.select([row.id]) } }
        func disk(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
        func wait(_ done: () -> Bool) async { for _ in 0..<100 where !done() { try? await Task.sleep(for: .milliseconds(20)) } }

        // S-008, S-009
        let log = Term(english: "log", translation: "registre", language: "fr")
        model.keep(log)
        check("a text that uses another word than its term is listed", model.counts[.terms] == 1, "\(model.counts)")
        model.complete("reg")
        check("a term's word is suggested while typing", model.completions.first == "registre", "\(model.completions)")
        model.complete("Enr")
        check("and the words of the translations", model.completions.first == "Enregistrer", "\(model.completions)")
        pick("Add a boat")
        model.focusEditor()
        // The box may already have the focus, still showing the text before.
        await wait { editor()?.window?.firstResponder === editor() && editor()?.string == model.draft }
        if let box = editor() {
            box.insertText("Ouvrir le reg", replacementRange: NSRange(location: 0, length: 0))
            await wait { !model.completions.isEmpty && box.completion != nil }
            check("typing in the box suggests the word", model.completions.first == "registre", "\(model.completions)")
            box.insertTab(nil)
            check("Tab finishes it", model.draft == "Ouvrir le registre", model.draft)
            box.insertText(" enr", replacementRange: box.selectedRange())
            await wait { box.completion == "enregistrer" }
            box.setSelectedRange(NSRange(location: 2, length: 0))
            check("moving away ends the suggestions", model.completions.isEmpty, "\(model.completions)")
        } else {
            check("the box is there", false)
        }
        model.revertDraft()
        check("the terms are still there after a restart", await restarted(model).library.terms == [log])
        pick("Open the log")
        model.acceptTerms()
        check("All Fine accepts a text without its term", model.counts[.terms] == 0, "\(model.counts)")
        model.removeTerms([log.id])

        // S-010
        assistant.usesApple = true
        assistant.appleStatus = { _ in .needsDownload }
        pick("Add a boat")
        await wait { assistant.apple == .needsDownload }
        check("without the language, a button offers it", assistant.apple == .needsDownload)
        assistant.appleStatus = { _ in .installed }
        assistant.appleTranslate = { text, _ in text == "Add a boat" ? "Ajoute l'annexe ?" : "Choisissez un quai" }
        assistant.translateWithApple()
        await wait { if case .answer = assistant.apple { true } else { false } }
        check("Apple's answer comes with French punctuation", assistant.apple == .answer("Ajoute l’annexe\u{202F}?"), "\(assistant.apple)")
        pick("Choose a berth for %@")
        try? await Task.sleep(for: .milliseconds(400))
        check("an answer that lost a part isn't shown", assistant.apple == .off, "\(assistant.apple)")

        // S-011, S-013
        pick("Add a boat")
        model.askClaude()
        await wait { assistant.claude != .working }
        check("no key: it says so", assistant.claude == .failed(.noKey))
        _ = assistant.saveKey("test")
        assistant.send = { _ in (Data(), 401) }
        model.askClaude()
        await wait { assistant.claude != .working }
        check("a refused key: it says so", assistant.claude == .failed(.invalidKey))
        assistant.send = { _ in throw URLError(.notConnectedToInternet) }
        model.askClaude()
        await wait { assistant.claude != .working }
        check("no network: it says so", { if case .failed(.network) = assistant.claude { true } else { false } }())
        model.draft = "Ajouter un bateau"
        assistant.send = { _ in (SeedData.claudeVersions, 200) }
        model.askClaude(.shorter)
        await wait { assistant.claude != .working }
        check("Claude's versions show", assistant.claude == .versions(SeedData.versions), "\(assistant.claude)")
        check("the text stays until another is picked", model.draft == "Ajouter un bateau" && disk(SeedData.catalog) == SeedData.harbor)
        model.revertDraft()

        // S-012
        model.select(Set(model.library.rows.filter { ["Add a boat", "ASK_SAVE", "Cancel"].contains($0.id.key) }.map(\.id)))
        model.prepareBatch()
        guard let batch = model.batch, check("the texts are counted before anything is sent", batch.rows.count == 3 && !batch.isStarted) else { return }
        assistant.send = { request in
            let sent = request.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? ""
            guard sent.contains("Add a boat") else { throw URLError(.timedOut) }
            return (SeedData.claude(#"{"translations":[{"id":1,"text":"Ajouter un bateau"},{"id":2,"text":"Annuler"}]}"#), 200)
        }
        model.start(batch)
        await batch.finish()
        check("a request that fails keeps the answers before it", batch.asked == 2 && batch.failure != nil && batch.answered.map(\.english) == ["Add a boat"], "\(batch.asked) \(batch.answered.map(\.english))")
        check("nothing is written before it is accepted", disk(SeedData.catalog) == SeedData.harbor && disk(SeedData.table) == SeedData.lighthouse)
        assistant.send = { _ in (SeedData.claude(#"{"translations":[{"id":1,"text":"Enregistrer ?"}]}"#), 200) }
        model.start(batch)
        await batch.finish()
        check("Continue asks for the rest", batch.isFinished && batch.answered.count == 2 && batch.failure == nil)
        if let refused = batch.answered.last { batch.refused.insert(refused.id) }
        model.accept(batch)
        check("only the answers kept are saved, marked to review", disk(SeedData.table) == SeedData.lighthouse
              && disk(SeedData.catalog).contains("\"state\" : \"needs_review\",\n            \"value\" : \"Ajouter un bateau\""))
        model.undo()
        check("one undo takes them back", disk(SeedData.catalog) == SeedData.harbor)

        model.prepareBatch()
        assistant.send = { _ in
            try await Task.sleep(for: .seconds(30))
            return (Data(), 200)
        }
        if let stopped = model.batch {
            model.start(stopped)
            stopped.stop()
            await stopped.finish()
            check("Stop ends it without an error", !stopped.isRunning && stopped.failure == nil && stopped.answered.isEmpty)
        }
        model.batch = nil
        model.select([])
        _ = assistant.saveKey(nil)
    }

    private static func editor() -> EditorTextView? {
        var views = NSApp.windows.compactMap(\.contentView)
        while let view = views.popLast() {
            if let box = view as? EditorTextView { return box }
            views += view.subviews
        }
        return nil
    }

    private static func restarted(_ model: AppModel) async -> AppModel {
        let again = AppModel(store: Store.url, log: model.log)
        await again.load()
        return again
    }
}
