# Fix log

### Two plural forms added at once damaged the edit (0.1.0, before release)
Both forms needed the same new `fr` object, so two insertions landed at one place. `TextFile.apply` now makes edits to the same text in rounds.
Rule: ranges are only good for one change of a given text; found by running on real files, not samples.

### A key written twice was edited in the wrong place (0.1.0, before release)
Tadpole's catalog has "Browsing" twice; the first was edited, apps read the last. The last one now wins.

### Suggested words vanished as soon as they appeared (0.2.0, before release)
AppKit moves the insertion point before it tells of the new text, so typing looked like moving away. The text and the insertion point after the last change are now compared.
Rule: test typing through the real text view (`insertText`), not by setting the draft.
