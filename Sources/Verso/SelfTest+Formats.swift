import AppTestKit
import Foundation
import TextCatalogKit

/// S-014 to S-016: Android, C# and Godot files edited through the app.
extension SelfTest {
    static func formats(_ model: AppModel) async {
        await SeedData.fill(model)
        await SeedData.addBuoy(model)
        func disk(_ path: String) -> String { (try? String(contentsOf: SeedData.buoy.appending(path: path), encoding: .utf8)) ?? "" }
        func save(_ key: String, _ text: String) {
            guard let row = model.library.rows.first(where: { $0.id.key == key }) else { return }
            model.select([row.id])
            model.draft = text
            model.saveDraft()
        }
        let files = ["android/res/values/strings.xml", "android/res/values-fr/strings.xml", "src/Strings.cs", "data/keeper.tres"]
        let before = files.map(disk)
        let rows = model.library.rows.filter { $0.project.name == "Buoy" }
        check("Android, C# and Godot texts are listed", Set(rows.map(\.id.key)) == ["light", "Bell", "keeper/name"], "\(rows.map(\.id.key)) \(model.library.failures)")

        save("light", "Allumer l’feu")
        check("an Android text goes to the French file only", disk(files[1]) == before[1].replacingOccurrences(of: "Allumer", with: "Allumer l’feu") && disk(files[0]) == before[0], disk(files[1]))
        save("Bell", "Sonner")
        check("a C# text is added to the French table", disk(files[2]) == before[2].replacingOccurrences(of: "Fr = new()\n{", with: "Fr = new()\n{\n        [\"Bell\"] = \"Sonner\","), disk(files[2]))
        save("keeper/name", "La gardienne")
        check("a Godot text changes in its resource", disk(files[3]) == before[3].replacingOccurrences(of: "Le gardien", with: "La gardienne"), disk(files[3]))

        // The French Android file changes outside: the other half of the pair is the one Verso opened.
        let outside = disk(files[1]).replacingOccurrences(of: "l’feu", with: "la lampe")
        try? Data(outside.utf8).write(to: SeedData.buoy.appending(path: files[1]))
        try? FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(5)], ofItemAtPath: SeedData.buoy.appending(path: files[1]).path)
        model.checkFiles()
        check("a change in the French Android file is read again", model.library.rows.first { $0.id.key == "light" }?.value == "Allumer la lampe")
        model.undo()
        model.undo()
        check("undo puts the C# and Godot files back", disk(files[2]) == before[2] && disk(files[3]) == before[3])
    }
}
