# Verso — User stories

Brief: `docs/BRIEF.md`. Approved on 2026-12-22.

---

## M1 One grid for everything (0.1.0)

### S-001 Add a project
As the user, I drop a project's folder on Verso and it lists the text files it found.
Screens: projects
Acceptance:
- [unit] Finds `.xcstrings` and Godot CSV; skips build folders and packages' checkouts.
- [self] The project stays in the sidebar after a restart.
Status: done

### S-002 Read and write without damage
As the user, I save one text and nothing else in the file changes.
Acceptance:
- [unit] Reading then writing every sample CSV and `.xcstrings` gives the same bytes.
- [unit] One edit changes only that text; plurals and unknown fields survive.
- [self] A file changed on disk meanwhile asks before it is replaced.
Status: done

### S-003 See English and French side by side
As the user, I scroll all the texts of a project, or of every project, in one grid.
Screens: grid
Acceptance:
- [self] 20,000 rows open and scroll without a visible pause.
- [snap] Long texts wrap in the editor, not in the grid.
- Other languages: a picker chooses the one shown beside English.
Status: done

### S-004 Edit from the keyboard
As the user, I press Return to edit, ⌘Return to save and go to the next, ⌘Z to undo.
Screens: grid
Acceptance:
- [self] Undo restores the text in the grid and in the file.
Status: done

### S-005 Search and replace
As the user, I search keys, English and French, in one project or all, and replace a word in the French after a preview.
Screens: search
Acceptance:
- [unit] Placeholders and keys are never replaced.
- [snap] The preview shows each text before and after.
Status: done

### S-006 Suggestions from my own translations
As the user, I select a text and see how I translated the same or similar English before; ⌘1 to ⌘3 uses one.
Screens: suggestions
Depends: S-003
Acceptance:
- [unit] Same text first, then similar ones with their score, the most used French first.
- [self] Suggestions show within a tenth of a second with every project loaded.
Status: done

### S-007 French checks
As the user, I see which texts break a rule, and fix the sure ones with one click.
Screens: checks
Acceptance:
- [unit] No-break spaces, « », ’ and …; placeholders missing or different; same English with several French versions; no French.
- [unit] Web addresses, times and code are left alone.
- [self] Fix Spacing changes only the selected texts, and undoes in one step.
Status: done

## M2 Words and AI (0.2.0)

### S-008 Terms
As the user, I keep a list of words with their French, for all projects or one (a sailing game: hold = cale).
Screens: terms
Acceptance:
- [unit] A text that uses another word for a term is reported.
Status: done

### S-009 Words suggested while typing
As the user, I type "enr" and see "enregistrer" from my terms and translations; Tab accepts it.
Screens: words
Acceptance:
- [unit] Words come from the terms first, then the memory, by how often they are used.
Status: done

### S-010 Apple Translation
As the user, I see Apple's translation under my own, with the house spacing applied.
Screens: suggestions
Acceptance:
- [unit] Placeholders are marked to be left alone; an answer that lost one is not shown.
- [self] Without the language installed, a button offers the download.
Status: done

### S-011 Ask Claude
As the user, I press ⌘J for three versions of a text, each with a short reason.
Screens: claude, settings-translation
Acceptance:
- [unit] The request holds only what the brief allows; no path or project name.
- [live] A real key returns three versions with the same placeholders.
- [self] No key, no network and a refused key each say what to do.
Status: done, except the [live] line: no key was at hand

### S-012 Translate a selection
As the user, I select many texts, ask Claude, and accept or refuse each answer in a list.
Screens: batch, review
Acceptance:
- [self] Nothing is written before I accept; Stop keeps the answers already received.
- [snap] The number of texts is shown before anything is sent.
Status: done

### S-013 Shorter, or clearer
As the user, I ask for a shorter or plainer version of the French I have.
Screens: claude
Acceptance:
- [self] The present text stays until I pick another.
Status: done

## M3 Every format (0.3.0)

### S-014 Android
As the user, I edit `values/strings.xml` and `values-fr/strings.xml` as one list.
Acceptance:
- [unit] Same bytes after reading and writing; `\'` and plurals are kept.
Status: done

### S-015 C#
As the user, I edit the English and French tables of `Strings.cs`.
Acceptance:
- [unit] Same bytes after reading and writing; comments stay.
- [unit] Files a script generates are read-only and name their source.
Status: done

### S-016 Godot characters
As the user, I edit the names and lines a game keeps in `.tres` files (`LocalText`).
Acceptance:
- [unit] Only `english` and `french` change; Godot loads the file after.
Status: done

## M4 Speed (0.4.0)

### S-017 Command line and MCP
As the user, I let Claude Code list, check and fix texts through Verso.
Acceptance:
- [self] `verso check <project>` exits 1 when a text breaks a rule; a change shows in the window.
Status: done

### S-018 Where a text is used
As the user, I see the lines of code that use a text, and open one.
Acceptance:
- [unit] Finds the key in Swift, Kotlin, C# and GDScript.
Status: done

### S-019 A link to a project
As the user, I open a project's texts from Slipway with `verso://project?path=<folder>`.
Acceptance:
- [self] A listed project is shown; one that isn't in the list is added only after I agree.
Status: done

### S-020 How much is translated
As the user, I see how much of each project is translated, and the bar moves as I save.
Screens: texts, project
Acceptance:
- [unit] 100% shows only when nothing is left.
- [self] A saved translation and its undo change the project's completion; a search doesn't.
- [snap] A ring per project in the sidebar, a bar under the list.
Status: done

### S-021 Verified
As the user, I tick each translation I have read, or all those with nothing to correct, until the project is complete and verified.
Screens: texts, project
Acceptance:
- [self] A tick stays after a restart, goes away when the text changes, and comes back with undo.
- [self] Verify All leaves the texts that have something to correct or review; one undo takes it back.
- [snap] The bar shows translated and verified; a finished project has a seal.
Status: done

## Later
- Other languages' own rules (LogKit already has German and Spanish: picked in the toolbar since M1).
- Models running on this Mac through oMLX.
- A panel inside the Godot editor.

## Dropped
- Opening any CSV of any size: Tablecruncher does it.
- Apple's on-device language model: poor results in the test of 2026-12-22.
