import Foundation
import Testing
@testable import TextCatalogKit

@Suite struct CodeSearchTests {
    @Test func findsKeysInEachLanguage() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "verso-code-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func put(_ path: String, _ content: String) throws {
            let url = root.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
        }
        try put("App/View.swift", #"""
        Text("Add a boat")
        Text("Add a boat now")
        notice = String(localized: "Saved \(edits.count) in \(names.map { name(of: $0) }.joined()).")
        Text("Say \"hi\"")
        String(format: L("%@ did not quit."), name)
        """#)
        try put("build/Copy.swift", #"Text("Add a boat")"#)
        try put("app/Main.kt", "text(R.string.add_boat)\ntext(R.string.add_boat_now)\nres.getQuantityString(R.plurals.boats, 2)\n")
        try put("app/AndroidManifest.xml", "<activity android:label=\"@string/add_boat\"/>\n<x a=\"@string/add_boat_now\"/>\n")
        try put("src/Main.cs", "var a = Strings.Get(\"Common_Cancel\");\n// Common_Cancel\n")
        try put("src/Main.axaml", "<Button Content=\"{l:T Common_Cancel}\"/>\n<Button Content=\"{l:T Common_Cancel2}\"/>\n")
        try put("ui/hud.gd", "label.text = tr(\"HUD_GOLD\")\nlabel.text = tr(&\"HUD_GOLD\") + tr(\"HUD_GOLD_2\")\n")
        try put("ui/hud.tscn", "text = \"HUD_GOLD\"\n")
        func uses(_ key: String, _ format: TextFile.Format) -> [String] {
            CodeSearch.uses(of: key, format: format, in: root).map { "\($0.file.lastPathComponent):\($0.line)" }
        }
        #expect(uses("Add a boat", .stringCatalog) == ["View.swift:1"])
        #expect(uses("Saved %lld in %@.", .stringCatalog) == ["View.swift:3"])
        #expect(uses("Saved %1$lld in %2$@.", .stringCatalog) == ["View.swift:3"])
        #expect(uses("Say \"hi\"", .stringCatalog) == ["View.swift:4"])
        #expect(uses("%@ did not quit.", .stringCatalog) == ["View.swift:5"])
        #expect(uses("%@", .stringCatalog) == [])
        #expect(uses("add_boat", .android) == ["AndroidManifest.xml:1", "Main.kt:1"])
        #expect(uses("boats", .android) == ["Main.kt:3"])
        #expect(uses("Common_Cancel", .cSharp) == ["Main.axaml:1", "Main.cs:1"])
        #expect(uses("HUD_GOLD", .godotCSV) == ["hud.gd:1", "hud.gd:2", "hud.tscn:1"])
        #expect(uses("pernelle/name", .godotResource) == [])
    }
}
