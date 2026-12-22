import Foundation
import TextCatalogKit

/// Two sample projects in /tmp, beside the test store, for snapshots and the self-test.
enum SeedData {
    static var folder: URL { Store.url.deletingPathExtension().appendingPathExtension("projects") }
    static var catalog: URL { folder.appending(path: "Harbor/Localization/Localizable.xcstrings") }
    static var table: URL { folder.appending(path: "Lighthouse/locale/strings.csv") }

    static func fill(_ model: AppModel) async {
        precondition(Store.isOverridden)
        try? FileManager.default.removeItem(at: folder)
        write(harbor, to: catalog)
        write(lighthouse, to: table)
        write("", to: folder.appending(path: "Harbor/.git/HEAD"))
        write(code, to: folder.appending(path: "Harbor/Sources/BoatList.swift"))
        write("", to: folder.appending(path: "Lighthouse/.git/HEAD"))
        await model.add([folder])
        model.sidebar = .all
    }

    static var buoy: URL { folder.appending(path: "Buoy") }

    /// A third project with the files of an Android app, a C# app and a Godot game.
    static func addBuoy(_ model: AppModel) async {
        let resources = "<resources>\n    <string name=\"%\">$</string>\n</resources>\n"
        write(resources.replacingOccurrences(of: "%", with: "light").replacingOccurrences(of: "$", with: "Turn on the light"), to: buoy.appending(path: "android/res/values/strings.xml"))
        write(resources.replacingOccurrences(of: "%", with: "light").replacingOccurrences(of: "$", with: "Allumer"), to: buoy.appending(path: "android/res/values-fr/strings.xml"))
        write("Dictionary<string, string> En = new()\n{\n    [\"Bell\"] = \"Ring the bell\",\n};\nDictionary<string, string> Fr = new()\n{\n};\n", to: buoy.appending(path: "src/Strings.cs"))
        write("[gd_resource type=\"Resource\" format=3]\n\n[sub_resource type=\"Resource\" id=\"name\"]\nenglish = \"The keeper\"\nfrench = \"Le gardien\"\n\n[resource]\nid = &\"keeper\"\n",
              to: buoy.appending(path: "data/keeper.tres"))
        write("", to: buoy.appending(path: ".git/HEAD"))
        await model.add([buoy])
    }

    static let versions = [
        Claude.Version(text: "Ajouter un bateau", reason: "Le plus direct, comme vos autres boutons"),
        Claude.Version(text: "Nouveau bateau", reason: "Plus court, courant en haut d’une liste"),
        Claude.Version(text: "Inscrire un bateau", reason: "Si la liste est le registre du port"),
    ]
    static var claudeVersions: Data {
        claude(String(decoding: (try? JSONEncoder().encode(["versions": versions])) ?? Data(), as: UTF8.self))
    }

    /// A reply of the Messages API that holds this JSON.
    static func claude(_ text: String) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": text]]])) ?? Data()
    }

    private static func write(_ text: String, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: url)
    }

    static func entry(_ key: String, _ french: String?, state: String = "translated", comment: String? = nil) -> String {
        func quoted(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        var parts: [String] = []
        if let comment { parts.append("      \"comment\" : \(quoted(comment))") }
        if let french {
            parts.append("""
                  "localizations" : {
                    "fr" : {
                      "stringUnit" : {
                        "state" : "\(state)",
                        "value" : \(quoted(french))
                      }
                    }
                  }
            """)
        }
        return "    \(quoted(key)) : {\n" + parts.joined(separator: ",\n") + "\n    }"
    }

    static let harbor = "{\n  \"sourceLanguage\" : \"en\",\n  \"strings\" : {\n" + [
        entry("%@ is ready", "%@ est prêt"),
        entry("Add a boat", nil, comment: "A button at the top of the list of boats"),
        entry("Cancel", "Annuler"),
        entry("Choose a berth for %@", "Choisissez un quai"),
        entry("Delete “%@”? This can’t be undone.", "Supprimer « %@ » ? Cette action est définitive."),
        entry("Done", "Terminé"),
        entry("Harbor master", "Capitaine de port", state: "needs_review"),
        entry("Open the log", "Ouvrir le journal"),
        entry("Save changes?", "Enregistrer les modifications ?"),
        entry("Tides: %lld today", "Marées : %lld aujourd'hui"),
    ].joined(separator: ",\n") + "\n  },\n  \"version\" : \"1.0\"\n}\n"

    static let code = """
    ContentUnavailableView("No boats", systemImage: "sailboat")
    Button("Add a boat") { model.add() }
        .help("Add a boat")
    Button("Open the log") { model.showLog = true }
    Text("Tides: \\(tides.count) today")

    """

    static let lighthouse = """
    keys,en,fr
    MENU_DONE,Done,OK
    MENU_CANCEL,Cancel,Annuler
    LAMP_LIT,"The lamp is lit, keeper.","La lampe est allumée, gardien."
    ASK_SAVE,Save the changes?,
    LAMP_OIL,Oil left: {oil},Huile restante\u{A0}: {oil}
    OPEN_LOG,Open the logbook,Ouvrir le journal de bord

    """
}
