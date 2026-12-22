import AppKit
import SwiftUI

/// The box where the translation is written. No-break spaces show as a small dot, so they can be told from plain ones.
struct TranslationEditor: NSViewRepresentable {
    @Binding var text: String
    let isEditable: Bool
    let language: String
    let focus: Int
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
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
        view.isEditable = isEditable
        if view.string != text {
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
        let typing = UndoManager()

        init(_ parent: TranslationEditor) {
            self.parent = parent
            focus = parent.focus
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }

        func undoManager(for view: NSTextView) -> UndoManager? { typing }
    }
}

final class EditorTextView: NSTextView {
    var onCancel: () -> Void = {}

    override func cancelOperation(_ sender: Any?) { onCancel() }

    // Tab goes on to the next control, as in a form.
    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(sender) }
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
