---
name: verso
description: Read, check and fix the translated texts of the user's apps and games with the `verso` command (the Verso app on this Mac) - find what isn't translated, how a text was translated before, the terms to use, where the code uses it, save French, correct punctuation. Use when adding or translating on-screen text, on "French", "translate", "missing strings", or before a commit that touches texts.
---

# Verso

`verso` runs commands in the Verso app; a change shows in its window and can be undone there. `verso check` reads the
files itself and needs no app.

## Rules

- Add `--json` and read it. Exit 0 is ok; otherwise read `error.message` and do what it says.
- Exit 5: the user hasn't allowed commands. Ask them to turn it on in Verso, Settings, General. Don't work around it.
- Before translating, run `verso suggest "<English>" --json` and use the translations and terms it gives.
- `text set` corrects French spacing and marks the text to review. Add `--reviewed` only when the user chose the words.
- `"verified": true` means the user read that translation and ticked it. Changing it takes the tick away, so ask first. No command ticks a text.
- `text fix` only reports without `--yes`. Show the user the count first.
- After adding a text to the code, build first (Xcode fills the catalog), then `verso check`.

## Commands

| Command | Does |
| --- | --- |
| `verso check [folder] [--only missing,placeholders,punctuation,review]` | Exits 1 when a text breaks a rule |
| `verso project list --json` | Projects, how many texts are translated, verified and to fix |
| `verso text list --project P --problem missing --json` | Find texts (also `--search`, `--limit`, `--offset`) |
| `verso text show "<key>" --project P --json` | One text, similar ones, terms, lines of code that use it |
| `verso text set "<key>" "<French>" --project P --json` | Save a translation (`--form one` for a plural) |
| `verso text fix --project P [--yes] --json` | Correct French punctuation |
| `verso suggest "<English>" --json` | How it was translated before |
| `verso term list --json` | Words always translated the same way |

Everything else: `verso help`. `verso mcp` serves the same commands to an MCP client.
