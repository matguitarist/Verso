import Foundation
import Testing
@testable import TextCatalogKit

@Suite struct TermTests {
    let book = TermBook([
        Term(english: "hold", translation: "cale", language: "fr"),
        Term(english: "Hold", translation: "soute", language: "fr", project: "/air"),
        Term(english: "save", translation: "enregistrer, sauvegarder", language: "fr"),
        Term(english: "Verso", language: "fr", staysEnglish: true),
        Term(english: "hold", translation: "Laderaum", language: "de"),
    ], language: "fr")

    private func missed(_ english: String, _ translation: String, _ project: String = "/sea") -> [String] {
        book.missed(english: english, translation: translation, project: project).map(\.translation)
    }

    @Test func reportsAnotherWord() {
        #expect(missed("Your hold is full", "Votre soute est pleine") == ["cale"])
        #expect(missed("Your holds are full", "Vos cales sont pleines").isEmpty)
        #expect(missed("Household", "Foyer").isEmpty)
        #expect(missed("{hold} left", "Reste {hold}").isEmpty)
    }

    @Test func aProjectsOwnTermWins() {
        #expect(missed("The hold", "La soute", "/air").isEmpty)
        #expect(missed("The hold", "La cale", "/air") == ["soute"])
    }

    @Test func takesOtherFormsOfAWord() {
        #expect(missed("Save the changes", "Enregistrez les modifications").isEmpty)
        #expect(missed("Save", "Sauvegarde").isEmpty)
        #expect(missed("Save", "Garder").count == 1)
    }

    @Test func aNameStaysAsItIs() {
        #expect(missed("Quit Verso", "Quitter Verso").isEmpty)
        #expect(missed("Quit Verso", "Quitter Recto").count == 1)
        #expect(missed("vice verso", "à l’envers").isEmpty)
    }
}

@Suite struct WordTests {
    @Test func termsFirstThenTheMostUsed() {
        var words = WordList(["Enregistrer le fichier", "Enregistrer", "Enregistrement en cours", "Éteindre"])
        #expect(words.completions(for: "enr") == ["enregistrer", "enregistrement"])
        #expect(words.completions(for: "Enr", terms: ["enrôler"]) == ["Enrôler", "Enregistrer", "Enregistrement"])
        #expect(words.completions(for: "ete") == ["éteindre"])
        #expect(words.completions(for: "en").isEmpty)
        #expect(words.completions(for: "enregistrer") == [])
        words.learn("Enregistrement, enregistrement")
        #expect(words.completions(for: "enr").first == "enregistrement")
    }
}

@Suite struct ClaudeTests {
    let context = Claude.Context(language: "French", reader: "English", tone: "Warm", terms: [Term(english: "hold", translation: "cale", language: "fr", project: "/Users/someone/Secret")])

    private func reply(_ text: String, stop: String = "end_turn") -> Data {
        try! JSONSerialization.data(withJSONObject: ["stop_reason": stop, "content": [["type": "thinking", "thinking": ""], ["type": "text", "text": text]]])
    }

    @Test func sendsOnlyWhatItMay() throws {
        var memory = TranslationMemory()
        memory.set(id: "/Users/someone/Secret/a.csv", english: "Full hold", translation: "Cale pleine", project: "Secret")
        let text = Claude.Text(english: "The hold", present: "", comment: "A title", form: nil, similar: memory.suggestions(for: "Full hold"))
        for body in [Claude.body(for: text, wish: .translate, context: context), Claude.body(for: [text], context: context)] {
            let sent = String(decoding: body, as: UTF8.self)
            #expect(sent.contains("The hold") && sent.contains("Cale pleine") && sent.contains("A title") && sent.contains("Warm"))
            #expect(!sent.contains("Secret") && !sent.contains("someone"))
            let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
            #expect(json["model"] as? String == "claude-opus-5-6")
            #expect(json["temperature"] == nil && json["thinking"] == nil)
        }
        let request = Claude.request(Data(), key: "k")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "k" && request.url?.host() == "api.anthropic.com")
    }

    @Test func readsAnswers() throws {
        #expect(try Claude.versions(from: reply(#"{"versions":[{"text":"La cale","reason":"Short"}]}"#), status: 200) == [.init(text: "La cale", reason: "Short")])
        #expect(try Claude.translations(from: reply(#"{"translations":[{"id":2,"text":"b"},{"id":1,"text":"a"}]}"#), status: 200) == [0: "a", 1: "b"])
    }

    @Test func saysWhyThereIsNoAnswer() {
        #expect(throws: Claude.Failure.invalidKey) { try Claude.versions(from: Data(), status: 401) }
        #expect(throws: Claude.Failure.busy) { try Claude.versions(from: Data(), status: 529) }
        #expect(throws: Claude.Failure.server("Low credit")) { try Claude.versions(from: Data(#"{"error":{"message":"Low credit"}}"#.utf8), status: 400) }
        #expect(throws: Claude.Failure.refused) { try Claude.versions(from: reply("", stop: "refusal"), status: 200) }
        #expect(throws: Claude.Failure.unusable) { try Claude.versions(from: reply(#"{"versions":["#, stop: "schema_enforcement_failed"), status: 200) }
        #expect(throws: Claude.Failure.unusable) { try Claude.versions(from: reply(#"{"versions":[]}"#, stop: "max_tokens"), status: 200) }
    }

    @Test func dropsAnAnswerThatLostAPart() {
        #expect(Claude.usable("Supprimer ?", for: "Delete %@?", isPlural: false, language: "fr") == nil)
        #expect(Claude.usable(" Supprimer %@ ? ", for: "Delete %@?", isPlural: false, language: "fr") == "Supprimer %@\u{202F}?")
        #expect(Claude.usable("", for: "Delete", isPlural: false, language: "fr") == nil)
    }
}
