import AppKit
import SwiftUI

/// The box where the translation is written. No-break spaces show as a small dot, so they can be told from plain ones.
struct TranslationEditor: NSViewRepresentable {
    @Binding var text: String
    let isEditable: Bool
    let language: String
    let focus: Int
    /// The word Tab puts in, when there is one.
    let completion: String?
    /// A word clicked under the box; the count tells one click from the next.
    let clicked: (count: Int, word: String)
    let onType: (String) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let view = EditorTextView(usingTextLayoutManager: false)
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: 15)
        view.textColor = .labelColor
        view.textContainerInset = NSSize(width: 4, height: 8)
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        // The file gets exactly what is typed.
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = true
        view.delegate = context.coordinator
        view.setAccessibilityLabel(String(localized: "Translation"))
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? EditorTextView else { return }
        context.coordinator.parent = self
        view.onCancel = onCancel
        view.completion = completion
        if clicked.count != context.coordinator.clicks {
            context.coordinator.clicks = clicked.count
            // Outside of this update: the text it changes is what is being read here.
            let word = clicked.word
            Task { view.finish(with: word) }
        }
        view.isEditable = isEditable
        if view.string != text {
            context.coordinator.typed = (text, (text as NSString).length)
            view.string = text
            // Another text, or a suggestion: what was typed before can't be undone into it.
            context.coordinator.typing.removeAllActions()
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
        if focus != context.coordinator.focus {
            context.coordinator.focus = focus
            view.window?.makeFirstResponder(view)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TranslationEditor
        var focus: Int
        var clicks: Int
        let typing = UndoManager()
        /// The text and the insertion point after the last change, to tell typing from moving.
        var typed = (text: "", at: 0)

        init(_ parent: TranslationEditor) {
            self.parent = parent
            focus = parent.focus
            clicks = parent.clicked.count
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? EditorTextView else { return }
            parent.text = view.string
            typed = (view.string, view.selectedRange().location)
            parent.onType(view.typedWord.map { (view.string as NSString).substring(with: $0) } ?? "")
        }

        /// Moving away from the word being typed ends its suggestions.
        func textViewDidChangeSelection(_ notification: Notification) {
            // While typing, AppKit moves the insertion point before it tells of the new text.
            guard let view = notification.object as? NSTextView, parent.completion != nil,
                  view.string == typed.text, view.selectedRange() != NSRange(location: typed.at, length: 0) else { return }
            parent.onType("")
        }

        func undoManager(for view: NSTextView) -> UndoManager? { typing }
    }
}

final class EditorTextView: NSTextView {
    var onCancel: () -> Void = {}
    var completion: String?

    /// The letters just before the insertion point, when no letter follows it.
    var typedWord: NSRange? {
        let text = string as NSString, at = selectedRange().location
        guard selectedRange().length == 0, at == text.length || !Self.isLetter(text.character(at: at)) else { return nil }
        var start = at
        while start > 0, Self.isLetter(text.character(at: start - 1)) { start -= 1 }
        return start < at ? NSRange(location: start, length: at - start) : nil
    }

    private static func isLetter(_ unit: unichar) -> Bool { UnicodeScalar(unit).map(CharacterSet.letters.contains) ?? false }

    /// Replaces the word being typed, as one step to undo.
    func finish(with word: String) {
        guard isEditable, let range = typedWord else { return }
        breakUndoCoalescing()
        insertText(word, replacementRange: range)
    }

    override func cancelOperation(_ sender: Any?) { onCancel() }

    // Tab takes the word suggested; without one it goes on to the next control, as in a form.
    override func insertTab(_ sender: Any?) {
        if let completion, typedWord != nil { finish(with: completion) } else { window?.selectNextKeyView(sender) }
    }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(sender) }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let layoutManager, let textContainer else { return }
        let text = string as NSString
        NSColor.tertiaryLabelColor.setFill()
        for i in 0..<text.length where text.character(at: i) == 0xA0 || text.character(at: i) == 0x202F {
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: i, length: 1), actualCharacterRange: nil)
            let box = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            NSBezierPath(ovalIn: NSRect(x: box.midX - 1, y: box.midY, width: 2, height: 2)).fill()
        }
    }
}
