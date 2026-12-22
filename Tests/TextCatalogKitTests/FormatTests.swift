import Foundation
import Testing
@testable import TextCatalogKit

private func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

@Suite struct AndroidTests {
    static let english = #"""
    <?xml version="1.0" encoding="utf-8"?>
    <resources xmlns:tools="http://schemas.android.com/tools">
        <string name="app_name" translatable="false">Harbor</string>
        <!-- The big button -->
        <string name="add">Add a boat</string>
        <string name="delete">Can\'t delete \"%1$s\"</string>
        <string name="less">&lt; 15 min &amp; more</string>
        <plurals name="boats">
            <item quantity="one">%1$d boat</item>
            <item quantity="other">%1$d boats</item>
        </plurals>
        <string name="styled">Press <b>OK</b></string>
        <string-array name="days">
            <item>Monday</item>
            <item>Tuesday</item>
        </string-array>
        <string name="long">Two
            lines\nand more</string>
    </resources>

    """#
    static let french = #"""
    <?xml version="1.0" encoding="utf-8"?>
    <resources>
        <string name="add">Ajouter un bateau</string>
        <string name="delete">Impossible d\'effacer «\u00A0%1$s\u00A0»</string>
        <plurals name="boats">
            <item quantity="one">%1$d bateau</item>
            <item quantity="other">%1$d bateaux</item>
        </plurals>
        <string name="styled">Appuyez sur <b>OK</b></string>
    </resources>

    """#

    static func file() throws -> TextFile {
        try TextFile(format: .android, bytes: bytes(english) + bytes(french), parts: [
            .init(language: "en", folder: "values", count: english.utf8.count), .init(language: "fr", folder: "values-fr", count: french.utf8.count),
        ])
    }

    static func french(of file: TextFile) -> String { String(decoding: file.bytes.dropFirst(file.parts[0].count), as: UTF8.self) }

    @Test func readsBothFilesAsOneList() throws {
        let file = try Self.file()
        #expect(file.languages == ["en", "fr"])
        #expect(file.entries.map(\.key) == ["add", "delete", "less", "boats", "boats", "styled", "days", "days", "long"])
        #expect(file.entry(key: "add")?.comment == "The big button")
        #expect(file.entry(key: "delete")?.values == ["en": "Can't delete \"%1$s\"", "fr": "Impossible d'effacer «\u{A0}%1$s\u{A0}»"])
        #expect(file.entry(key: "less")?.values["en"] == "< 15 min & more")
        #expect(file.entry(key: "boats", variation: ["plural", "one"])?.values["fr"] == "%1$d bateau")
        #expect(file.entry(key: "styled")?.values["en"] == "Press <b>OK</b>")
        #expect(file.entry(key: "days", variation: ["array", "2"])?.values["en"] == "Tuesday")
        #expect(file.entry(key: "long")?.values["en"] == "Two lines\nand more")
    }

    @Test func anEditStaysInItsFileAndIsEscaped() throws {
        var file = try Self.file()
        let original = file
        let undo = try file.apply([
            TextEdit(key: "add", language: "fr", value: "L'ajout < \"2\" & 3 ?"),
            TextEdit(key: "boats", variation: ["plural", "other"], language: "fr", value: "%1$d\u{A0}navires"),
        ])
        #expect(String(decoding: file.bytes.prefix(file.parts[0].count), as: UTF8.self) == Self.english)
        #expect(Self.french(of: file) == Self.french
            .replacingOccurrences(of: ">Ajouter un bateau<", with: ">L\\'ajout &lt; \\\"2\\\" &amp; 3 ?<")
            .replacingOccurrences(of: "%1$d bateaux", with: "%1$d\\u00A0navires"))
        try file.undo(undo)
        #expect(file.bytes == original.bytes)
        #expect(file.parts == original.parts)
    }

    @Test func addsWhatFrenchLacksWhereEnglishHasIt() throws {
        var file = try Self.file()
        try file.apply([
            TextEdit(key: "less", language: "fr", value: "Moins"),
            TextEdit(key: "long", language: "fr", value: "Deux\nlignes"),
        ])
        #expect(Self.french(of: file) == Self.french
            .replacingOccurrences(of: "»</string>\n", with: "»</string>\n    <string name=\"less\">Moins</string>\n")
            .replacingOccurrences(of: "<b>OK</b></string>\n", with: "<b>OK</b></string>\n    <string name=\"long\">Deux\\nlignes</string>\n"))
    }

    @Test func addsAPluralWithBothForms() throws {
        let empty = "<resources>\n</resources>\n"
        var file = try TextFile(format: .android, bytes: bytes(Self.english) + bytes(empty), parts: [
            .init(language: "en", folder: "values", count: Self.english.utf8.count), .init(language: "fr", folder: "values-fr", count: empty.utf8.count),
        ])
        try file.apply([
            TextEdit(key: "boats", variation: ["plural", "one"], language: "fr", value: "%1$d bateau"),
            TextEdit(key: "boats", variation: ["plural", "other"], language: "fr", value: "%1$d bateaux"),
        ])
        #expect(Self.french(of: file) == """
        <resources>
            <plurals name="boats">
                <item quantity="one">%1$d bateau</item>
                <item quantity="other">%1$d bateaux</item>
            </plurals>
        </resources>

        """)
    }

    @Test func refusesABrokenTag() throws {
        var file = try Self.file()
        let before = file.bytes
        #expect(throws: TextFileError.badTags) { try file.apply([TextEdit(key: "styled", language: "fr", value: "Appuyez sur <b>OK")]) }
        #expect(file.bytes == before)
    }

    @Test func keepsSpacesAndFirstSigns() throws {
        var file = try Self.file()
        for value in [" espace ", "a  b", "@nom", "?", "C:\\n", "é’…"] {
            try file.apply([TextEdit(key: "add", language: "fr", value: value)])
            #expect(file.entry(key: "add")?.values["fr"] == value)
        }
    }

    @Test func foldersNameLanguages() {
        #expect(["values-fr", "values-pt-rBR", "values-b+sr+Latn", "values-night", "values-v31", "values-sw600dp", "values"].map(AndroidLayout.language)
            == ["fr", "pt-BR", "sr-Latn", nil, nil, nil, nil])
    }
}

@Suite struct CSharpTests {
    static let source = #"""
    namespace App;

    public static class Strings
    {
        public static readonly Dictionary<string, string> En = new()
        {
            // Buttons
            ["Cancel"] = "Cancel",
            ["Quote"] = "Say \"hi\" to {0}",  // shown once
            ["Long"] = "One " +
                "two",
            ["Path"] = @"C:\new ""x""",
            ["Last"] = "Last"
        };

        public static readonly IReadOnlyDictionary<string, string> Fr = new Dictionary<string, string>
        {
            ["Cancel"] = "Annuler",  // court
            { "Long", "Un deux" }
        };

        public static readonly Dictionary<string, int> Sizes = new() { ["Cancel"] = 3 };
    }

    """#

    @Test func readsTheTables() throws {
        let file = try TextFile(format: .cSharp, bytes: bytes(Self.source))
        #expect(file.languages == ["en", "fr"])
        #expect(file.entries.map(\.key) == ["Cancel", "Quote", "Long", "Path", "Last"])
        #expect(file.entry(key: "Cancel")?.comment == "Buttons")
        #expect(file.entry(key: "Quote")?.values == ["en": "Say \"hi\" to {0}"])
        #expect(file.entry(key: "Long")?.values == ["en": "One two", "fr": "Un deux"])
        #expect(file.entry(key: "Path")?.values["en"] == "C:\\new \"x\"")
    }

    @Test func editsAndAddsKeepingComments() throws {
        var file = try TextFile(format: .cSharp, bytes: bytes(Self.source))
        let undo = try file.apply([
            TextEdit(key: "Cancel", language: "fr", value: "Non\n\"merci\""),
            TextEdit(key: "Quote", language: "fr", value: "Dites « bonjour » à {0}"),
            TextEdit(key: "Path", language: "fr", value: "C:\\x"),
            TextEdit(key: "Last", language: "fr", value: "Dernier"),
        ])
        #expect(String(decoding: file.bytes, as: UTF8.self) == Self.source
            .replacingOccurrences(of: "\"Annuler\",  // court\n", with: "\"Non\\n\\\"merci\\\"\",  // court\n        [\"Quote\"] = \"Dites « bonjour » à {0}\",\n")
            .replacingOccurrences(of: "\"Un deux\" }\n", with: "\"Un deux\" },\n        [\"Path\"] = \"C:\\\\x\",\n        [\"Last\"] = \"Dernier\",\n"))
        try file.undo(undo)
        #expect(file.bytes == bytes(Self.source))
    }

    @Test func otherCodeIsNotATable() {
        #expect(!CSharpLayout.looksRight(bytes("class Strings { Dictionary<string, string> Paths = new() { [\"a\"] = \"b\" }; }")))
    }
}

@Suite struct GodotResourceTests {
    static let source = #"""
    [gd_resource type="Resource" script_class="Villager" load_steps=4 format=3 uid="uid://abc"]

    [ext_resource type="Script" path="res://villager.gd" id="1_v"]

    [sub_resource type="Resource" id="name"]
    script = ExtResource("text")
    english = "Old [Pernelle]"
    french = "Mémé Pernelle"

    [sub_resource type="Resource" id="line_1"]
    script = ExtResource("text")
    english = "She said \"no\".
    Twice."

    [resource]
    script = ExtResource("1_v")
    id = &"pernelle"
    lines = Array[ExtResource("text")]([SubResource("line_1"),
    SubResource("name")])
    height = 0.88

    """#

    @Test func readsNamesAndLines() throws {
        let file = try TextFile(format: .godotResource, bytes: bytes(Self.source))
        #expect(file.languages == ["en", "fr"])
        #expect(file.entries.map(\.key) == ["pernelle/name", "pernelle/line_1"])
        #expect(file.entries[0].values == ["en": "Old [Pernelle]", "fr": "Mémé Pernelle"])
        #expect(file.entries[1].values == ["en": "She said \"no\".\nTwice."])
    }

    @Test func onlyTheWordsChange() throws {
        var file = try TextFile(format: .godotResource, bytes: bytes(Self.source))
        let undo = try file.apply([
            TextEdit(key: "pernelle/name", language: "fr", value: "Mamie"),
            TextEdit(key: "pernelle/line_1", language: "fr", value: "Elle a dit \"non\".\nDeux \\ fois."),
        ])
        #expect(String(decoding: file.bytes, as: UTF8.self) == Self.source
            .replacingOccurrences(of: "Mémé Pernelle", with: "Mamie")
            .replacingOccurrences(of: "Twice.\"\n", with: "Twice.\"\nfrench = \"Elle a dit \\\"non\\\".\nDeux \\\\ fois.\"\n"))
        try file.undo(undo)
        #expect(file.bytes == bytes(Self.source))
    }
}

@Suite struct ManyFormatsTests {
    @Test func scansReadsAndWritesEachFormat() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "verso-formats-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func put(_ path: String, _ content: String) throws {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
        }
        let resources = "android/app/src/main/res"
        try put("\(resources)/values/strings.xml", AndroidTests.english)
        try put("\(resources)/values-fr/strings.xml", AndroidTests.french)
        try put("\(resources)/values-night/strings.xml", "<resources/>")
        try put("android/lib/src/main/res/values/strings.xml", AndroidTests.english)  // no other language
        try put("tv/res/values/strings.xml", "<!-- Generated by tools/gen-android-strings.py from Strings.cs. Do not edit. -->\n" + AndroidTests.english.dropFirst(39))
        try put("tv/res/values-fr/strings.xml", AndroidTests.french)
        try put("src/App/Localization/Strings.cs", CSharpTests.source)
        try put("src/App/Other.cs", CSharpTests.source)
        try put("data/villagers/pernelle.tres", GodotResourceTests.source)
        try put("data/ship.tres", "[gd_resource type=\"Resource\" format=3]\n\n[resource]\nspeed = 3\n")
        let found = ProjectScanner.files(in: root)
        #expect(found.map { $0.url.path.components(separatedBy: root.lastPathComponent + "/")[1] }.sorted()
            == ["\(resources)/values/strings.xml", "data/villagers/pernelle.tres", "src/App/Localization/Strings.cs", "tv/res/values/strings.xml"])
        #expect(found.compactMap(\.generator) == ["tools/gen-android-strings.py"])

        let url = root.appending(path: "\(resources)/values/strings.xml")
        var file = try TextFile(contentsOf: url)
        #expect(file.url(at: url, language: "fr").path.hasSuffix("values-fr/strings.xml"))
        let old = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int
        try file.apply([TextEdit(key: "add", language: "fr", value: "Ajout")])
        try file.write(to: url)
        #expect(try file.bytesOnDisk(at: url) == file.bytes)
        // The English file wasn't written again.
        #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int == old)
        #expect(try TextFile(contentsOf: url).entry(key: "add")?.values["fr"] == "Ajout")
    }
}
