import Foundation
import Testing
@testable import TextCatalogKit

@Suite struct FrenchPunctuationTests {
    @Test(arguments: [
        ("Supprimer ?", "Supprimer\u{202F}?"),
        ("Supprimer?", "Supprimer\u{202F}?"),
        ("Nom : %@", "Nom\u{A0}: %@"),
        ("Nom: %@", "Nom\u{A0}: %@"),
        ("%@ ; reste", "%@\u{202F}; reste"),
        ("Quoi ?!", "Quoi\u{202F}?!"),
        ("«Bonjour»", "«\u{A0}Bonjour\u{A0}»"),
        ("« Bonjour »", "«\u{A0}Bonjour\u{A0}»"),
        ("Supprimer “%@” ?", "Supprimer «\u{A0}%@\u{A0}»\u{202F}?"),
        ("Le \"dock\" est là", "Le «\u{A0}dock\u{A0}» est là"),
        ("L'app d'%@", "L’app d’%@"),
        ("Attendez...", "Attendez…"),
        ("**Important :** lisez", "**Important\u{A0}:** lisez"),
        ("Voir https://a.fr/?b=c ?", "Voir https://a.fr/?b=c\u{202F}?"),
    ])
    func fixes(_ text: String, _ fixed: String) {
        let result = FrenchPunctuation.check(text)
        #expect(result.fixed == fixed)
        #expect(!result.issues.isEmpty)
        #expect(FrenchPunctuation.check(fixed).issues.isEmpty)
    }

    @Test(arguments: [
        "À 12:30", "https://example.com/?page=2", "Rendez-vous sur http://a.b:8080/x;y", "\u{60}defaults read : x ?\u{60}", "{0:N1} Mo", "[color=red]a[/color]",
        "<a href=\"x\">lien</a>", "R&amp;D", "Prêt\u{202F}!", "Nom\u{A0}: x", "«\u{A0}Il dit “oui”\u{A0}»", "Touche ⌘;", "(!)", "../dossier", ":", "?", "Prix\u{202F}: 5",
        "[aide](https://a.fr/a:b)", "Ouvrir",
    ])
    func leavesAlone(_ text: String) {
        #expect(FrenchPunctuation.check(text) == .init(fixed: text, issues: []))
    }
}

@Suite struct PlaceholderTests {
    @Test func sameNeedsInAnotherOrder() {
        #expect(Placeholders.difference(source: "%@ of %lld", translation: "%2$lld sur %1$@") == nil)
        #expect(Placeholders.difference(source: "{0} in {port}", translation: "À {port}, {0}") == nil)
        #expect(Placeholders.difference(source: "50% done, %d%%", translation: "50 % de fait, %d %%") == nil)
    }

    @Test func findsWhatIsLostOrSwapped() {
        #expect(Placeholders.difference(source: "Delete %@?", translation: "Supprimer ?")?.missing == ["1:@"])
        #expect(Placeholders.difference(source: "%@ of %lld", translation: "%lld sur %@") != nil)
        #expect(Placeholders.difference(source: "{port}", translation: "{ports}")?.extra == ["{ports}"])
    }

    @Test func aPluralFormMayDropItsNumber() {
        #expect(Placeholders.difference(source: "%lld file", translation: "Un fichier", isPlural: true) == nil)
        #expect(Placeholders.difference(source: "One file", translation: "%lld fichier", isPlural: true) != nil)
    }

    @Test func replacesWordsNotPlaceholders() {
        #expect(Replacement(find: "port", with: "havre").applied(to: "Le port {port}, transport") == "Le havre {port}, transhavre")
        #expect(Replacement(find: "port", with: "havre", wholeWords: true).applied(to: "Le port {port}, transport") == "Le havre {port}, transport")
        #expect(Replacement(find: "Port", with: "Havre", matchesCase: false).applied(to: "port") == "Havre")
        #expect(Replacement(find: "d", with: "x").applied(to: "%d") == nil)
        #expect(Replacement(find: "", with: "x").applied(to: "abc") == nil)
    }
}

@Suite struct TranslationMemoryTests {
    private func memory() -> TranslationMemory {
        var memory = TranslationMemory()
        for (id, project, translation) in [("1", "A", "Terminé"), ("2", "B", "Terminé"), ("3", "C", "OK")] {
            memory.set(id: id, english: "Done", translation: translation, project: project)
        }
        memory.set(id: "4", english: "Delete this file?", translation: "Supprimer ce fichier ?", project: "A")
        memory.set(id: "5", english: "Delete this folder?", translation: "Supprimer ce dossier\u{202F}?", project: "B")
        memory.set(id: "6", english: "The weather is fine", translation: "Il fait beau", project: "B")
        return memory
    }

    @Test func theSameTextFirstAndTheMostUsedOnTop() {
        let found = memory().suggestions(for: "Done")
        #expect(found.map(\.translation) == ["Terminé", "OK"])
        #expect(found[0].score == 1 && found[0].count == 2 && found[0].projects == ["A", "B"])
        #expect(memory().suggestions(for: "Done", excluding: "3").map(\.translation) == ["Terminé"])
    }

    @Test func similarTextsByHowCloseTheyAre() {
        let found = memory().suggestions(for: "Delete these files?")
        #expect(found.map(\.english) == ["Delete this file?", "Delete this folder?"])
        #expect(found.allSatisfy { $0.score < 1 && $0.score >= 0.6 })
    }

    @Test func countsVersionsAndFollowsEdits() {
        var memory = memory()
        #expect(memory.versions(of: "Done") == 2)
        memory.set(id: "3", english: "Done", translation: "Terminé", project: "C")
        #expect(memory.versions(of: "Done") == 1)
        memory.set(id: "7", english: "Delete this file?", translation: "Supprimer ce fichier\u{202F}?", project: "C")
        #expect(memory.versions(of: "Delete this file?") == 1)  // only the spacing differs
        memory.set(id: "7", english: "Delete this file?", translation: nil, project: "C")
        #expect(memory.suggestions(for: "Delete this file?")[0].count == 1)
    }

    @Test func numberedPlaceholdersAreNoOtherVersion() {
        var memory = TranslationMemory()
        memory.set(id: "1", english: "%@, %@", translation: "%@, %@", project: "A")
        memory.set(id: "2", english: "%@, %@", translation: "%1$@, %2$@", project: "B")
        #expect(memory.versions(of: "%@, %@") == 1)
        memory.set(id: "3", english: "%@, %@", translation: "%2$@, %1$@", project: "C")
        #expect(memory.versions(of: "%@, %@") == 2)
    }

    @Test func distanceStopsEarly() {
        #expect(TranslationMemory.distance(Array("chat".unicodeScalars), Array("chien".unicodeScalars), atMost: 9) == 3)
        #expect(TranslationMemory.distance(Array("chat".unicodeScalars), Array("zzzz".unicodeScalars), atMost: 1) == 2)
    }
}
