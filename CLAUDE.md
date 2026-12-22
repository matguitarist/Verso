# Verso

A native macOS app in SwiftUI that edits the texts of all my projects in one window, English beside French, with
suggestions from my own translations. Plan: `docs/BRIEF.md`, `docs/STORIES.md`.

Shared rules for my Mac apps (build and check, design rules, skills, git):
@~/.claude/mac-app-conventions.md

Shared rules for how every project is laid out and named:
@~/.claude/project-layout.md

## Rules of this app

- A project's files are the source. Verso keeps no copy of a text; `projects.json` holds only the list of projects and the English marked All Fine.
- An edit is a `Splice` of the file's bytes, never a file written again from a model. `TextFile.apply` reads the result before keeping it and returns what undoes it.
- Before a write, `AppModel.save` reads the file again; a text that changed there asks (`Conflict`). Undo only touches a file that is exactly as Verso left it (hash).
- A new format is a layout beside `CatalogLayout` and `CSVLayout`: ranges in, splices out, with a test that gives the same bytes back.
- Files a `tools/gen*` script writes are read-only here.
- French rules are in `FrenchPunctuation`; every case it must leave alone (web addresses, times, code, tags) is a test.

- Claude (`Claude.swift` makes the request and reads the answer, `Assistant` sends it) is asked only on a click. It never gets a path or a project's name: a unit test checks the request. An answer that lost a placeholder is dropped (`Claude.usable`). Nothing proposed is saved until the person takes it; a batch is saved "needs_review".
- The API key is in the Keychain, in memory in test runs. Tests put their own answers in `Assistant.send`, `appleStatus` and `appleTranslate`: no network, no cost.
- Terms, tones and All Fine marks are in `SavedState` (`projects.json`); a new field there is optional, so older lists still open.

## Layout

- `Sources/TextCatalogKit/` files, memory, checks, project scan. No SwiftUI. Tests in `Tests/TextCatalogKitTests/`.
- `Sources/Verso/` the app. `Library` (every line, made off the main thread), `AppModel` (list, draft, save, undo), `TextTable` (NSTableView: 20,000 lines), `EditorPanel`.
- `build.sh` builds, signs and installs `~/Applications/Verso.app`. Release: `tools/release.sh` (`release.conf`); it needs a Sparkle key first.

## Checks specific to this app

- `VERSO_REAL=<folder> swift test --scratch-path ~/Library/Developer/Verso/test-build` edits every text of real projects in memory and checks the bytes come back. It writes nothing.
- Tests, snapshots and the self-test use sample projects in /tmp (`SeedData`). Never save into a real project from a test.
- `tools/l10n-check.sh` lists strings with no French.
