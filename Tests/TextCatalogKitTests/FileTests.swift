import Foundation
import Testing
@testable import TextCatalogKit

private func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }
private func text(_ file: TextFile) -> String { String(decoding: file.bytes, as: UTF8.self) }

@Suite struct StringCatalogTests {
    /// As Xcode writes it: " : ", sorted keys, an empty entry over three lines.
    static let xcode = """
    {
      "sourceLanguage" : "en",
      "strings" : {
        "" : {

        },
        "%lld files" : {
          "comment" : "Files left \\"to copy\\"",
          "localizations" : {
            "en" : {
              "variations" : {
                "plural" : {
                  "one" : {
                    "stringUnit" : {
                      "state" : "translated",
                      "value" : "%lld file"
                    }
                  },
                  "other" : {
                    "stringUnit" : {
                      "state" : "translated",
                      "value" : "%lld files"
                    }
                  }
                }
              }
            }
          }
        },
        "Copy" : {

        },
        "Done" : {
          "extractionState" : "manual",
          "localizations" : {
            "de" : {
              "stringUnit" : {
                "state" : "translated",
                "value" : "Fertig"
              }
            },
            "fr" : {
              "stringUnit" : {
                "state" : "needs_review",
                "value" : "Fini\\nou é"
              }
            }
          }
        },
        "Verso" : {
          "shouldTranslate" : false
        }
      },
      "version" : "1.0"
    }
    """

    @Test func readsTexts() throws {
        let file = try TextFile(format: .stringCatalog, bytes: bytes(Self.xcode))
        #expect(file.languages == ["en", "de", "fr"])
        #expect(file.entries.map(\.key) == ["%lld files", "%lld files", "Copy", "Done"])
        #expect(file.entries[0].variationName == "one" && file.entries[0].isPlural && file.source(of: file.entries[0]) == "%lld file")
        #expect(file.entries[0].comment == "Files left \"to copy\"")
        #expect(file.source(of: file.entries[2]) == "Copy" && file.entries[2].values["fr"] == nil)
        #expect(file.entries[3].values["fr"] == "Fini\nou é" && file.entries[3].states["fr"] == "needs_review")
    }

    @Test func oneEditChangesOnlyThatText() throws {
        var file = try TextFile(format: .stringCatalog, bytes: bytes(Self.xcode))
        let undo = try file.apply([TextEdit(key: "Done", language: "fr", value: "Terminé « \"a\\b\" »")])
        #expect(text(file) == Self.xcode.replacingOccurrences(of: "Fini\\nou é", with: "Terminé « \\\"a\\\\b\\\" »").replacingOccurrences(of: "needs_review", with: "translated"))
        try file.undo(undo)
        #expect(text(file) == Self.xcode)
    }

    @Test func aPunctuationFixKeepsTheState() throws {
        var file = try TextFile(format: .stringCatalog, bytes: bytes(Self.xcode))
        try file.apply([TextEdit(key: "Done", language: "fr", value: "Fini", mark: .unchanged)])
        #expect(file.entry(key: "Done")?.states["fr"] == "needs_review")
    }

    @Test func addsALanguageAsXcodeWouldWriteIt() throws {
        var file = try TextFile(format: .stringCatalog, bytes: bytes(Self.xcode))
        let undo = try file.apply([TextEdit(key: "Copy", language: "fr", value: "Copier")])
        #expect(text(file).contains("""
            "Copy" : {
              "localizations" : {
                "fr" : {
                  "stringUnit" : {
                    "state" : "translated",
                    "value" : "Copier"
                  }
                }
              }
            },
        """))
        try file.undo(undo)
        #expect(text(file) == Self.xcode)
        // Between two languages, in alphabetical order.
        try file.apply([TextEdit(key: "Done", language: "es", value: "Hecho")])
        let keys = ["\"de\" :", "\"es\" :", "\"fr\" :"].map { text(file).range(of: $0, range: text(file).range(of: "\"Done\"")!.upperBound..<text(file).endIndex)!.lowerBound }
        #expect(keys == keys.sorted())
        #expect((try JSONSerialization.jsonObject(with: Data(file.bytes))) is [String: Any])
    }

    @Test func addsPluralFormsOneByOne() throws {
        var file = try TextFile(format: .stringCatalog, bytes: bytes(Self.xcode))
        let undo = try file.apply(["other", "one"].map { TextEdit(key: "%lld files", variation: ["variations", "plural", $0], language: "fr", value: "%lld " + $0) })
        let done = file.bytes
        let redo = try file.undo(undo)
        #expect(text(file) == Self.xcode)
        try file.undo(redo)
        #expect(file.bytes == done)
        #expect(file.entry(key: "%lld files", variation: ["variations", "plural", "one"])?.values["fr"] == "%lld one")
        let root = try #require(JSONSerialization.jsonObject(with: Data(file.bytes)) as? NSDictionary)
        #expect(root.value(forKeyPath: "strings.%lld files.localizations.fr.variations.plural.other.stringUnit.value") as? String == "%lld other")
        #expect(root.value(forKeyPath: "strings.%lld files.localizations.en.variations.plural.other.stringUnit.value") as? String == "%lld files")
    }

    @Test func followsPythonsStyleToo() throws {
        let python = "{\n  \"sourceLanguage\": \"en\",\n  \"strings\": {\n    \"Copy\": {}\n  },\n  \"version\": \"1.0\"\n}\n"
        var file = try TextFile(format: .stringCatalog, bytes: bytes(python))
        try file.apply([TextEdit(key: "Copy", language: "fr", value: "Copier")])
        #expect(text(file).contains("    \"Copy\": {\n      \"localizations\": {\n        \"fr\": {\n"))
        #expect(text(file).hasSuffix("\"version\": \"1.0\"\n}\n"))
    }

    @Test func aKeyWrittenTwiceIsReadAsAppsReadIt() throws {
        let twice = #"{"sourceLanguage":"en","strings":{"A":{"localizations":{"fr":{"stringUnit":{"state":"translated","value":"un"}}}},"A":{"localizations":{"fr":{"stringUnit":{"state":"translated","value":"deux"}}}}}}"#
        var file = try TextFile(format: .stringCatalog, bytes: bytes(twice))
        #expect(file.entries.count == 1 && file.entries[0].values["fr"] == "deux")
        try file.apply([TextEdit(key: "A", language: "fr", value: "trois")])
        #expect(text(file) == twice.replacingOccurrences(of: "deux", with: "trois"))
    }

    @Test func refusesDamagedFiles() {
        #expect(throws: TextFileError.self) { try TextFile(format: .stringCatalog, bytes: bytes("{ \"strings\" : { \"a\" : ")) }
        #expect(throws: TextFileError.self) { try TextFile(format: .stringCatalog, bytes: bytes("{ \"a\\")) }
        #expect(throws: TextFileError.self) { try TextFile(format: .stringCatalog, bytes: bytes("")) }
        #expect(throws: TextFileError.notText) { try TextFile(format: .stringCatalog, bytes: [0x7B, 0xFF, 0x7D]) }
    }
}

@Suite struct GodotCSVTests {
    static let csv = "keys,en,fr\r\nA,Hello,Bonjour\r\nB,\"One, two\",\"Un, \"\"deux\"\"\"\r\n\r\nC,Three\r\nD,\"Two\nlines\",\r\n"

    @Test func readsTexts() throws {
        let file = try TextFile(format: .godotCSV, bytes: bytes(Self.csv))
        #expect(file.languages == ["en", "fr"] && file.entries.map(\.key) == ["A", "B", "C", "D"])
        #expect(file.entry(key: "B")?.values["fr"] == "Un, \"deux\"")
        #expect(file.entry(key: "C")?.values["fr"] == nil && file.entry(key: "D")?.values["en"] == "Two\nlines")
    }

    @Test func oneEditChangesOnlyThatText() throws {
        var file = try TextFile(format: .godotCSV, bytes: bytes(Self.csv))
        var undo = try file.apply([TextEdit(key: "A", language: "fr", value: "Salut, vous")])
        #expect(text(file) == Self.csv.replacingOccurrences(of: "Bonjour", with: "\"Salut, vous\""))
        try file.undo(undo)
        undo = try file.apply([TextEdit(key: "C", language: "fr", value: "Trois"), TextEdit(key: "D", language: "fr", value: "Deux")])
        #expect(text(file) == Self.csv.replacingOccurrences(of: "C,Three", with: "C,Three,Trois").replacingOccurrences(of: "lines\",", with: "lines\",Deux"))
        try file.undo(undo)
        #expect(text(file) == Self.csv)
    }

    @Test func knowsAGodotFileFromAnotherTable() {
        #expect(CSVLayout.looksRight(bytes(Self.csv)))
        #expect(CSVLayout.looksRight(bytes("key;en;fr_CA\n")))
        #expect(!CSVLayout.looksRight(bytes("keys,date,amount\n")))
        #expect(!CSVLayout.looksRight(bytes("name,en,fr\n")))
        #expect(!CSVLayout.looksRight([]))
    }
}

@Suite struct ScannerTests {
    @Test func findsProjectsAndSkipsBuilds() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "verso-scan-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func put(_ path: String, _ content: String) throws {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
        }
        let catalog = StringCatalogTests.xcode
        try put("mac/App/.git/HEAD", "")
        try put("mac/App/Localization/Localizable.xcstrings", catalog)
        try put("mac/App/build/checkouts/Kit/Localizable.xcstrings", catalog)
        try put("mac/App/.build/Localizable.xcstrings", catalog)
        try put("mac/App/tools/gen-strings.py", "OUT = ROOT / \"Gen\" / \"Made.xcstrings\"")
        try put("mac/App/Gen/Made.xcstrings", catalog)
        try put("games/Game/.git/HEAD", "")
        try put("games/Game/locale/strings.csv", "keys,en,fr\nA,B,C\n")
        try put("games/Game/data/prices.csv", "item,price\nA,1\n")
        try put("games/Empty/.git/HEAD", "")
        #expect(ProjectScanner.projects(in: root).map(\.lastPathComponent) == ["App", "Game"])
        #expect(ProjectScanner.projects(in: root.appending(path: "mac/App")).count == 1)
        let app = ProjectScanner.files(in: root.appending(path: "mac/App"))
        #expect(app.map(\.url.lastPathComponent) == ["Made.xcstrings", "Localizable.xcstrings"])
        #expect(app.map(\.generator) == ["tools/gen-strings.py", nil])
        #expect(ProjectScanner.files(in: root.appending(path: "games/Game")).map(\.url.lastPathComponent) == ["strings.csv"])
    }
}

/// VERSO_REAL=<folder>: reads every catalog of real projects, edits each text in memory and puts it back. Nothing is written.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["VERSO_REAL"] != nil)) struct RealFileTests {
    @Test func everyRealFileComesBackTheSame() throws {
        let root = URL(filePath: ProcessInfo.processInfo.environment["VERSO_REAL"]!)
        var texts = 0, files = 0, spacing = 0, placeholders = 0
        var sample: [String] = [], memory = TranslationMemory()
        for project in ProjectScanner.projects(in: root) {
            for found in ProjectScanner.files(in: project) {
                let original = try TextFile(contentsOf: found.url)
                files += 1
                if found.generator == nil {
                    let picked = stride(from: 0, to: original.entries.count, by: max(1, original.entries.count / 12)).map { original.entries[$0] }
                    let missed = picked.filter { !CodeSearch.patterns(for: $0.key, format: original.format).isEmpty && CodeSearch.uses(of: $0.key, format: original.format, in: project, limit: 1).isEmpty }
                    print("USES \(original.format) \(project.lastPathComponent)/\(found.url.lastPathComponent) missed \(missed.count) of \(picked.count): \(missed.prefix(4).map(\.key))")
                }
                if original.format != .stringCatalog { print("FILE \(original.format) \(project.lastPathComponent)/\(found.url.lastPathComponent) \(original.entries.count) \(found.generator ?? "")") }
                texts += original.entries.count
                // Every French text changed at once, then undone; then the same words written again.
                let edits = original.entries.compactMap { entry in
                    entry.otherForms.contains("fr") || !original.languages.contains("fr") ? nil : TextEdit(key: entry.key, variation: entry.variation, language: "fr", value: (entry.values["fr"] ?? "") + " \"é\\'\n", mark: .unchanged)
                }
                var file = original
                let undo = try file.apply(edits)
                #expect(file.entries.count == original.entries.count, "\(found.url.path)")
                for edit in edits.prefix(50) { #expect(file.entry(key: edit.key, variation: edit.variation)?.values["fr"] == edit.value) }
                try file.undo(undo)
                #expect(file.bytes == original.bytes, "\(found.url.path)")
                try file.apply(original.entries.compactMap { entry in entry.values["fr"].map { TextEdit(key: entry.key, variation: entry.variation, language: "fr", value: $0, mark: .unchanged) } })
                #expect(file.bytes == original.bytes, "rewriting \(found.url.path)")
                for entry in original.entries {
                    guard let french = entry.values["fr"] else { continue }
                    let source = original.source(of: entry)
                    memory.set(id: found.url.path + entry.key + entry.variationName, english: source, translation: french, project: project.lastPathComponent)
                    let result = FrenchPunctuation.check(french)
                    #expect(FrenchPunctuation.check(result.fixed).issues.isEmpty, "\(french) → \(result.fixed)")
                    if !result.issues.isEmpty { spacing += 1; sample.append("\(result.issues) \(french.prefix(110)) → \(result.fixed.prefix(110))") }
                    if let difference = Placeholders.difference(source: source, translation: french, isPlural: entry.isPlural) {
                        placeholders += 1
                        print("PLACEHOLDER \(project.lastPathComponent): \(source.prefix(90)) | \(french.prefix(90)) \(difference)")
                    }
                }
            }
        }
        let clock = ContinuousClock()
        let slowest = ["Looks once a day for a new version on GitHub.", "Done", "Delete “%@”? This can’t be undone.", "The new language applies after a restart."].map { text in clock.measure { _ = memory.suggestions(for: text) } }.max()!
        print("REAL files \(files) texts \(texts) punctuation \(spacing) placeholders \(placeholders) slowest suggestion \(slowest)")
        for line in stride(from: 0, to: sample.count, by: max(1, sample.count / 40)).map({ sample[$0] }) { print("SAMPLE", line) }
    }
}
