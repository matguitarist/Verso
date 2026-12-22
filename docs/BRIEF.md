# Verso

Every text of my apps and games in one window, English beside French, with suggestions from what I have already translated.
(Working name: verso is the other side of a page. Decided by the agent.)

## Replaces
Editing `.xcstrings` in Xcode, `strings.xml`, `Strings.cs` and Godot's `strings.csv` each in its own editor, and a
`python3` script for each batch of French.

## What the numbers say (measured 2026-12-22, my own projects)
- 60 files, about 18,700 texts: 14,900 in 43 `.xcstrings`, 2,600 in 13 Android `strings.xml`, 850 in 3 `Strings.cs`, 394 in TradeWind's CSV.
- Only 5 texts have no French, so finding gaps is not the main job.
- 2,324 English texts are used in two projects or more: a translation memory has plenty to offer from the first day.
- 407 English texts have two or more different French versions ("The new language applies after a restart." has four).
  Some are right (Prêt, Prête, Prêts), some are not.
- About 780 different French texts have a plain space before `: ; ! ?` where the house rule wants a no-break one.

## Main jobs
1. **Translate** what is new or changed, with suggestions beside the text.
2. **Find and fix** a text, in one project or in all of them.
3. **Review** what a check found: spacing, placeholders, two French versions of one English text.

## Data
- Project: name, folder, its text files, note about its tone
- Text: key, English, French (and any other language the file has), comment, state, file
- Term: English, French, note, "never translate"
- Memory: built from the projects' own files, never typed in by hand

## Suggestions, in this order
1. **My own translations**: same or similar English, with the project it comes from. Instant, offline.
2. **Terms**: the glossary's word, also offered while typing.
3. **Apple Translation**: on this Mac, free, offline.
4. **Claude**: only when asked. Three versions with a reason, or a whole selection at once.

Tested on this Mac (macOS 27.3):
- Apple Translation keeps `%@`, `%1$lld` and `{port}` in the texts tried, and does sentences well. Single words need context it
  can't be given: "Open" became "ouvert", "Hold" (a ship's) became "Contention". It writes `'` where the house style wants `’`,
  so its answers go through the French rules before they show.
- Apple's on-device language model was poor at this: asked for three versions of "Delete “%@”?…", it returned pieces of its
  own instructions. Not used in version one.

## Platforms
Mac only, macOS 26.4 or later: Swift 6, SwiftUI (AppKit's table for the grid if SwiftUI's is slow at 18,700 rows).

## Shape
Sidebar window: projects on the left, the grid in the middle, suggestions on the right. Works offline without Claude.

## Rules
- The files in each project stay the source. Verso keeps no copy that could disagree with them.
- Saving changes only the texts edited: the rest of the file stays the same byte for byte.
- A file that changed on disk since it was read is never overwritten without asking.
- Files written by a `tools/gen-*-strings.py` script are read-only and name the file to edit instead.
- Claude is sent the text, its comment, the project's tone note, matching terms and a few similar translations. Never a file, a path
  or a project's name. The key is in the Keychain.
- Nothing from AI is saved until I accept it, and it is marked "to review" where the file format has that state.

## Kits
AppShellKit (updates, language, Help), FileKit (settings, Keychain), AgentKit (command line and MCP), AppTestKit (self-test,
snapshots). New: **TextCatalogKit**, a target inside Verso: readers, writers, memory and checks. It becomes its own package
when a second app needs it.

## Reference
Poedit (list, editor and suggestions side by side, a local memory) and Tablecruncher (a fast grid). Ideas only:
Tablecruncher is GPL v3 and C++, so none of its code.
Others exist: several App Store apps translate `.xcstrings` with AI, one also lists Android, and Xcode 27 translates with
agents. In a quick search none listed Godot and C# files too, or a memory shared between projects. That is the reason to build it.

## Look
Native, accent: system. English and French.

## Not in version one
General CSV editing, accounts, sharing, translating documents or websites, Windows and Linux.
