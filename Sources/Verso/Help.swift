import Foundation

/// The pages of the Help window.
enum Help {
    static var articles: [HelpArticle] {
        [
            HelpArticle(id: "start", title: String(localized: "Projects and Files"), symbol: "folder", sections: [
                HelpSectionContent(paragraphs: [
                    String(localized: "Drop a project’s folder on the window, or a folder that holds several projects. Verso lists the texts of every translation file it finds (Apple .xcstrings, Android strings.xml, C# Strings.cs, Godot .csv and .tres), and skips build folders."),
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
                    HelpShortcut("⇧⌘Return", String(localized: "Verify and go to the next text")),
                    HelpShortcut("⌘K", String(localized: "Verify the selected texts")),
                    HelpShortcut("Esc", String(localized: "Go back to the saved text")),
                    HelpShortcut("⌘1, ⌘2, ⌘3", String(localized: "Use a suggestion")),
                    HelpShortcut("Tab", String(localized: "Finish the word being typed")),
                    HelpShortcut("⌘4", String(localized: "Use Apple’s translation")),
                    HelpShortcut("⌘J", String(localized: "Ask Claude for three versions")),
                    HelpShortcut("⌘5, ⌘6, ⌘7", String(localized: "Use one of Claude’s versions")),
                    HelpShortcut("⇧⌘J", String(localized: "Translate the selected texts with Claude")),
                    HelpShortcut("⌘T", String(localized: "Add a term")),
                    HelpShortcut("⌘Z", String(localized: "Undo, in the file too")),
                    HelpShortcut("⌥⌘F", String(localized: "Find and replace")),
                ]),
            ]),
            HelpArticle(id: "help", title: String(localized: "Terms, Apple and Claude"), symbol: "character.book.closed", sections: [
                HelpSectionContent(bullets: [
                    String(localized: "**Terms**: words you always translate the same way, for all projects or one, and names that stay in English. Verso lists the texts that use another word."),
                    String(localized: "**Apple Translation**: made on this Mac. It is better with sentences than with single words."),
                    String(localized: "**Claude**: three versions of a text, or a translation of each selected text, only when you ask. It needs an API key, in Settings."),
                    String(localized: "**Tone**: Control-click a project to say how it speaks. Claude reads this note."),
                ]),
                HelpSectionContent(paragraphs: [String(localized: "Nothing Claude or Apple proposes is saved until you choose it.")]),
            ]),
            HelpArticle(id: "checks", title: String(localized: "Checks"), symbol: "checkmark.seal", sections: [
                HelpSectionContent(bullets: [
                    String(localized: "**Punctuation**: no-break spaces before : ; ! ? and inside « », curly apostrophes and …. Select texts, then choose Fix Punctuation (⇧⌘P)."),
                    String(localized: "**Placeholders**: a part the app fills in, like %@ or {name}, that is missing, added or in another order."),
                    String(localized: "**Several Versions**: the same English translated in different ways. When each one is right, choose All Fine."),
                    String(localized: "**Verified**: tick a translation once you have read it. The tick goes away when the text changes. A project with every text translated and verified shows a seal."),
                ]),
            ]),
        ]
    }
}
