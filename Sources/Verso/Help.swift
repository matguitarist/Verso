import Foundation

/// The pages of the Help window.
enum Help {
    static var articles: [HelpArticle] {
        [
            HelpArticle(id: "start", title: String(localized: "Projects and Files"), symbol: "folder", sections: [
                HelpSectionContent(paragraphs: [
                    String(localized: "Drop a project’s folder on the window, or a folder that holds several projects. Verso lists the texts of every String Catalog (.xcstrings) and Godot translation CSV it finds, and skips build folders."),
                    String(localized: "The files in your projects stay the source. Saving a text changes only that text: the rest of the file stays the same."),
                    String(localized: "When a text changed in its file while you were editing it, Verso asks which one to keep."),
                ]),
            ]),
            HelpArticle(id: "translate", title: String(localized: "Translate and Edit"), symbol: "character.cursor.ibeam", sections: [
                HelpSectionContent(paragraphs: [
                    String(localized: "Your Translations shows how you translated the same English, or English close to it, in all your projects. Nothing leaves your Mac."),
                    String(localized: "In the box, a small dot marks a no-break space."),
                ]),
                HelpSectionContent(heading: String(localized: "Shortcuts"), shortcuts: [
                    HelpShortcut("Return", String(localized: "Edit the selected text")),
                    HelpShortcut("⌘Return", String(localized: "Save and go to the next text")),
                    HelpShortcut("Esc", String(localized: "Go back to the saved text")),
                    HelpShortcut("⌘1, ⌘2, ⌘3", String(localized: "Use a suggestion")),
                    HelpShortcut("⌘Z", String(localized: "Undo, in the file too")),
                    HelpShortcut("⌥⌘F", String(localized: "Find and replace")),
                ]),
            ]),
            HelpArticle(id: "checks", title: String(localized: "Checks"), symbol: "checkmark.seal", sections: [
                HelpSectionContent(bullets: [
                    String(localized: "**Punctuation**: no-break spaces before : ; ! ? and inside « », curly apostrophes and …. Select texts, then choose Fix Punctuation (⇧⌘P)."),
                    String(localized: "**Placeholders**: a part the app fills in, like %@ or {name}, that is missing, added or in another order."),
                    String(localized: "**Several Versions**: the same English translated in different ways. When each one is right, choose All Fine."),
                ]),
            ]),
        ]
    }
}
