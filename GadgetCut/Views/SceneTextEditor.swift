import AppKit
import SwiftUI

// MARK: - SceneTextEditor

/// NSTextView wrapper for the scene script.
///
/// SwiftUI's `TextEditor` replaces its content whenever the bound value is
/// assigned, which moves the insertion point to the end on every keystroke.
/// This wrapper only pushes text into the view when the string actually
/// differs, so typing keeps the caret where the user left it. The character
/// limit is enforced in the delegate before the edit lands, which also avoids
/// the model truncating the string under the caret.
struct SceneTextEditor: NSViewRepresentable {
    @Binding var text: String
    var maxLength: Int = 80
    var isEditable: Bool = true

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.focusRingType = .none

        guard let textView = scrollView.documentView as? NSTextView else {
            return scrollView
        }
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.font = .systemFont(ofSize: 12)
        textView.textColor = NSColor(Theme.text)
        textView.insertionPointColor = NSColor(Theme.accent)
        textView.drawsBackground = false
        textView.focusRingType = .none
        textView.textContainerInset = NSSize(width: 3, height: 5)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.string = text
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }
        textView.isEditable = isEditable
        // The important line: never reassign the string while the user is
        // typing. `textDidChange` keeps the binding in sync, so a difference
        // here means the model changed the text (scene switch, rewrite).
        if textView.string != text {
            textView.string = text
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SceneTextEditor
        weak var textView: NSTextView?

        init(_ parent: SceneTextEditor) {
            self.parent = parent
        }

        func textView(
            _ textView: NSTextView,
            shouldChangeTextIn affectedCharRange: NSRange,
            replacementString: String?
        ) -> Bool {
            guard let replacement = replacementString else { return true }
            let current = textView.string as NSString
            let candidate = current.replacingCharacters(in: affectedCharRange, with: replacement)
            if candidate.count <= parent.maxLength { return true }

            // Paste or dictation that would overflow: insert only what fits.
            let base = current.replacingCharacters(in: affectedCharRange, with: "")
            var clipped = ""
            for character in replacement {
                if base.count + clipped.count + 1 > parent.maxLength { break }
                clipped.append(character)
            }
            guard !clipped.isEmpty else { return false }
            textView.insertText(clipped, replacementRange: affectedCharRange)
            return false
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            guard parent.text != textView.string else { return }
            parent.text = textView.string
        }
    }
}
