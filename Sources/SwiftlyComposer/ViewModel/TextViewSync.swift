#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers

/// Keeps the text view and the ``ComposerModel`` in step.
///
/// Typing, autocorrection, dictation and IME input are applied by UIKit
/// itself, so the system keyboard behaves natively; once the text is
/// committed (no marked text), the change is found by comparing the view's
/// text with the model's and replayed on the model, which then restyles the
/// text in place. Return and deleting a paragraph break are handled by the
/// model directly, because their meaning depends on blocks (leaving a list,
/// outdenting). Commands such as formatting re-render from the model.
@MainActor
final class TextViewSync: NSObject, UITextViewDelegate, ComposerTextViewHandler {
    private unowned let viewModel: ComposerViewModel
    private var isApplying = false
    private var pendingEdit: (range: NSRange, text: String)?
    private let attachmentCache = MentionAttachmentCache()
    /// The Markdown before the input being composed, to keep it within the character limit.
    private var committedPlainText = ""

    init(viewModel: ComposerViewModel) {
        self.viewModel = viewModel
    }

    private var textView: ComposerTextView { viewModel.textView }

    private var renderer: ComposerRenderer {
        ComposerRenderer(
            style: viewModel.style,
            mentionRenderer: viewModel.mentionRenderer,
            traitCollection: textView.traitCollection,
            attachmentCache: attachmentCache
        )
    }

    // MARK: - Model → view

    /// Runs a model change and shows its result.
    func perform(_ change: (inout ComposerModel) -> ComposerUpdate) {
        guard !viewModel.isPlainTextMode else { return }
        commitPendingInput()
        render(change(&viewModel.model))
    }

    func apply(_ action: ComposerAction) {
        if viewModel.isPlainTextMode {
            switch action {
            case .undo: textView.undoManager?.undo()
            case .redo: textView.undoManager?.redo()
            default: break
            }
            return
        }
        perform { $0.apply(action) }
    }

    func render(_ update: ComposerUpdate) {
        switch update.textUpdate {
        case .keep:
            break
        case .select(let range):
            setSelection(range)
        case .replaceAll(let document, let selection):
            show(document, selection: selection)
        }
        publish(update)
    }

    func rerender() {
        attachmentCache.attachments.removeAll()
        if viewModel.isPlainTextMode {
            setPlainText(viewModel.plainText)
        } else {
            show(viewModel.model.document, selection: viewModel.model.selection)
            refreshTypingAttributes()
        }
    }

    private func show(_ document: Document, selection: TextRange) {
        isApplying = true
        defer { isApplying = false }

        let attributed = renderer.attributedString(for: document)
        let storage = textView.textStorage
        if storage.string == attributed.string {
            restyle(storage, as: attributed)
        } else {
            // Tell the keyboard, so predictions and autocorrection restart from the new text.
            textView.inputDelegate?.textWillChange(textView)
            storage.setAttributedString(attributed)
            textView.inputDelegate?.textDidChange(textView)
        }
        setSelection(selection)
        textView.trailingDecoration = renderer.trailingDecoration(for: document)
        if textView.isFirstResponder {
            textView.scrollRangeToVisible(textView.selectedRange)
        }
    }

    /// Sets the attributes of runs that differ from `attributed`, leaving the
    /// characters alone. Typing usually changes no attributes, so the text
    /// storage isn't edited and autocorrection, spell checking and inline
    /// predictions carry on undisturbed.
    private func restyle(_ storage: NSTextStorage, as attributed: NSAttributedString) {
        var changes: [(NSRange, [NSAttributedString.Key: Any])] = []
        attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, range, _ in
            var effective = NSRange()
            let current = storage.attributes(at: range.location, longestEffectiveRange: &effective, in: range)
            if effective != range || !NSDictionary(dictionary: current).isEqual(to: attributes) {
                changes.append((range, attributes))
            }
        }
        guard !changes.isEmpty else { return }
        storage.beginEditing()
        for (range, attributes) in changes {
            storage.setAttributes(attributes, range: range)
        }
        storage.endEditing()
    }

    private func setSelection(_ range: TextRange) {
        let range = NSRange(range)
        guard textView.selectedRange != range else { return }
        isApplying = true
        textView.selectedRange = range
        isApplying = false
    }

    private func publish(_ update: ComposerUpdate) {
        let model = viewModel.model
        viewModel.actionStates = update.actionStates
        viewModel.linkAction = update.linkAction
        viewModel.suggestion = viewModel.offered(update.suggestion)
        viewModel.isEmpty = model.document.paragraphs == [Paragraph()]
        refreshTypingAttributes()

        let autocorrection: UITextAutocorrectionType = model.isComposingCommand ? .no : .default
        if textView.autocorrectionType != autocorrection {
            textView.autocorrectionType = autocorrection
            if textView.isFirstResponder { textView.reloadInputViews() }
        }
        updateContentHeight()
        if case .replaceAll = update.textUpdate { viewModel.onContentChange?() }
    }

    private func refreshTypingAttributes() {
        guard !viewModel.isPlainTextMode, textView.markedTextRange == nil else { return }
        textView.typingAttributes = renderer.typingAttributes(for: viewModel.model)
    }

    func updateContentHeight() {
        let width = textView.bounds.width
        guard width > 0 else { return }
        let height = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        if abs(viewModel.contentHeight - height) > 0.5 {
            viewModel.contentHeight = height
        }
    }

    // MARK: - View → model

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard !viewModel.isPlainTextMode, !isApplying, textView.markedTextRange == nil else { return true }
        commitPendingInput()

        if text == "\n" {
            if viewModel.returnKeyBehavior == .send {
                viewModel.send()
                return false
            }
            if TextRange(range) != viewModel.model.selection {
                _ = viewModel.model.select(TextRange(range))
            }
            perform { $0.enter() }
            return false
        }

        if text.isEmpty, range.length > 0,
           (textView.text as NSString).substring(with: range).contains("\n") {
            let selected = textView.selectedRange
            if range.length == 1, selected.length == 0 {
                let isBackspace = NSMaxRange(range) == selected.location
                perform { isBackspace ? $0.backspace() : $0.delete() }
            } else {
                perform { $0.replaceText(in: TextRange(range), with: "") }
            }
            return false
        }

        pendingEdit = (range, text)
        return true
    }

    func textViewDidChange(_ textView: UITextView) {
        guard !isApplying else { return }
        if viewModel.isPlainTextMode {
            plainTextDidChange()
            return
        }
        // Wait for IME composition and dictation to finish before updating the model.
        guard textView.markedTextRange == nil, !self.textView.isAwaitingDictation else {
            updateContentHeight()
            return
        }
        reconcile()
    }

    /// Called when marked text is committed or dictation finishes.
    func inputDidCommit() {
        if viewModel.isPlainTextMode, !isApplying, textView.markedTextRange == nil, textView.text != committedPlainText {
            plainTextDidChange()
            return
        }
        guard !isApplying, !viewModel.isPlainTextMode, textView.markedTextRange == nil, !textView.isAwaitingDictation,
              textView.textStorage.string != viewModel.model.document.renderedText
        else { return }
        reconcile()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard !isApplying, !viewModel.isPlainTextMode, textView.markedTextRange == nil, !self.textView.isAwaitingDictation,
              textView.textStorage.string == viewModel.model.document.renderedText
        else { return }
        let range = TextRange(textView.selectedRange)
        guard range != viewModel.model.selection else { return }
        render(viewModel.model.select(range))
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        viewModel.isFocused = true
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        viewModel.isFocused = false
    }

    /// Commits marked (IME) text and brings the model up to date with the view.
    private func commitPendingInput() {
        if textView.markedTextRange != nil {
            textView.unmarkText()
        }
        if textView.textStorage.string != viewModel.model.document.renderedText {
            reconcile()
        }
    }

    /// Replays the difference between the view's text and the model's on the model.
    private func reconcile() {
        defer { pendingEdit = nil }
        let viewText = textView.textStorage.string
        let modelText = viewModel.model.document.renderedText
        guard viewText != modelText else { return }

        let range: TextRange
        let replacement: String
        if let edit = pendingEdit,
           edit.range.location + edit.range.length <= (modelText as NSString).length,
           (modelText as NSString).replacingCharacters(in: edit.range, with: edit.text) == viewText {
            range = TextRange(edit.range)
            replacement = edit.text
        } else {
            (range, replacement) = Self.difference(from: modelText, to: viewText, near: viewModel.model.selection.start)
        }

        render(viewModel.model.replaceText(in: range, with: replacement))
        if textView.textStorage.string != viewModel.model.document.renderedText {
            // The model refused some of the input, e.g. past the character limit.
            show(viewModel.model.document, selection: viewModel.model.selection)
            refreshTypingAttributes()
        }

        // Keep the caret where UIKit put it (e.g. after autocorrection) when the texts agree.
        let viewSelection = TextRange(textView.selectedRange)
        if viewModel.model.document.renderedText == textView.textStorage.string,
           viewSelection != viewModel.model.selection {
            render(viewModel.model.select(viewSelection))
        }
    }

    /// The smallest replacement that turns `old` into `new`, on Unicode scalar boundaries.
    ///
    /// An insertion or deletion inside a run of equal characters ("a" typed
    /// next to "a") could sit at several offsets; it is moved back towards
    /// `cursor`, where the user was editing, so it takes the right formatting.
    static func difference(from old: String, to new: String, near cursor: Int? = nil) -> (TextRange, String) {
        let old = Array(old.utf16)
        let new = Array(new.utf16)
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }
        if prefix > 0, UTF16.isLeadSurrogate(old[prefix - 1]) { prefix -= 1 }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            suffix += 1
        }
        if suffix > 0, UTF16.isTrailSurrogate(old[old.count - suffix]) { suffix -= 1 }

        var start = prefix
        var removed = Array(old[prefix..<(old.count - suffix)])
        var inserted = Array(new[prefix..<(new.count - suffix)])
        if let cursor, removed.isEmpty != inserted.isEmpty {
            // Slide a pure insertion or deletion left while the text stays the same.
            var moving = removed.isEmpty ? inserted : removed
            while start > cursor, let last = moving.last, old[start - 1] == last,
                  !UTF16.isTrailSurrogate(last), !UTF16.isLeadSurrogate(last) {
                moving = [old[start - 1]] + moving.dropLast()
                start -= 1
            }
            if removed.isEmpty { inserted = moving } else { removed = moving }
        }
        let replacement = String(decoding: inserted, as: UTF16.self)
        return (TextRange(start: start, end: start + removed.count), replacement)
    }

    // MARK: - Plain-text mode

    func plainTextModeDidChange() {
        if viewModel.isPlainTextMode {
            if textView.markedTextRange != nil { textView.unmarkText() }
            if textView.textStorage.string != viewModel.model.document.renderedText { reconcile() }
            textView.isPlainTextMode = true
            setPlainText(viewModel.model.markdown)
            viewModel.actionStates = Dictionary(uniqueKeysWithValues: ComposerAction.allCases.map { ($0, .disabled) })
            viewModel.linkAction = .disabled
            viewModel.suggestion = nil
        } else {
            textView.isPlainTextMode = false
            render(viewModel.model.setContent(markdown: viewModel.plainText))
        }
    }

    private func plainTextDidChange() {
        if textView.markedTextRange == nil {
            limitPlainText()
            committedPlainText = textView.text
        }
        let isChanged = viewModel.plainText != textView.text
        viewModel.plainText = textView.text
        viewModel.isEmpty = textView.text.isEmpty
        updateContentHeight()
        if isChanged { viewModel.onContentChange?() }
    }

    /// Cuts what was just typed or pasted to the room left. Deleting is always allowed.
    private func limitPlainText() {
        let old = committedPlainText
        let new: String = textView.text
        guard let limit = viewModel.characterLimit, new.count > limit, new.count > old.count else { return }
        let (range, inserted) = Self.difference(from: old, to: new)
        let kept = (old as NSString).replacingCharacters(in: NSRange(range), with: "")
        let fitting = String(inserted.prefix(max(0, limit - kept.count)))
        setPlainText((old as NSString).replacingCharacters(in: NSRange(range), with: fitting))
        isApplying = true
        textView.selectedRange = NSRange(location: range.start + fitting.utf16.count, length: 0)
        isApplying = false
    }

    func setPlainText(_ text: String) {
        isApplying = true
        defer { isApplying = false }
        let attributes: [NSAttributedString.Key: Any] = [.font: viewModel.style.font, .foregroundColor: viewModel.style.textColor]
        textView.attributedText = NSAttributedString(string: text, attributes: attributes)
        textView.typingAttributes = attributes
        textView.trailingDecoration = nil
        committedPlainText = text
        let isChanged = viewModel.plainText != text
        viewModel.plainText = text
        viewModel.isEmpty = text.isEmpty
        defer { if isChanged { viewModel.onContentChange?() } }
        updateContentHeight()
    }

    // MARK: - ComposerTextViewHandler

    func handleReturn() -> Bool {
        if viewModel.returnKeyBehavior == .send {
            viewModel.send()
            return true
        }
        guard !viewModel.isPlainTextMode else { return false }
        perform { $0.enter() }
        return true
    }

    func insertNewline() {
        if viewModel.isPlainTextMode {
            textView.insertTextIgnoringReturnHandling("\n")
        } else {
            perform { $0.enter() }
        }
    }

    func handleEscape() -> Bool {
        guard viewModel.mode != .newMessage else { return false }
        viewModel.cancelMode()
        return true
    }

    /// ⌘Return sends once something receives messages.
    var sendsWithCommandReturn: Bool { viewModel.onSend != nil }

    func send() {
        viewModel.send()
    }

    /// Up Arrow edits the last message only from an empty new message; otherwise it moves the cursor.
    var canEditLastMessage: Bool {
        viewModel.onEditLastMessage != nil && viewModel.mode == .newMessage && viewModel.voiceState == .idle && textView.text.isEmpty
    }

    func editLastMessage() {
        viewModel.onEditLastMessage?()
    }

    /// Has the keyboard apply its pending correction, as moving the cursor does, before the
    /// field changes size: iOS would leave its highlight where the text was. Text being
    /// composed is left alone.
    func finishAutocorrection() {
        guard textView.isFirstResponder, textView.markedTextRange == nil else { return }
        textView.inputDelegate?.selectionWillChange(textView)
        textView.inputDelegate?.selectionDidChange(textView)
    }

    /// Commits marked text and brings the model up to date before reading it.
    func commitInput() {
        guard !viewModel.isPlainTextMode else {
            if textView.markedTextRange != nil { textView.unmarkText() }
            return
        }
        commitPendingInput()
    }

    /// Backspace at the start of a paragraph leaves or outdents blocks, so the
    /// model handles it instead of UIKit.
    func handleBackspaceAtParagraphStart() -> Bool {
        guard !viewModel.isPlainTextMode else { return false }
        commitPendingInput()
        let model = viewModel.model
        guard model.selection.isEmpty else { return false }
        let cursor = model.selection.start
        let paragraph = model.document.paragraphIndex(containing: cursor)
        guard model.document.startOffset(ofParagraph: paragraph) == cursor else { return false }
        perform { $0.backspace() }
        return true
    }

    func paste(from pasteboard: UIPasteboard) {
        if let data = pasteboard.data(forPasteboardType: UTType.html.identifier),
           let html = String(data: data, encoding: .utf8) {
            let fragment = Document(html: html, mentionDetector: viewModel.model.mentionDetector)
            perform { $0.insert(fragment) }
        } else if let string = pasteboard.string {
            perform { $0.replaceText(string) }
        }
    }

    func copySelection(to pasteboard: UIPasteboard, cut: Bool) -> Bool {
        commitPendingInput()
        let selection = viewModel.model.selection
        guard !selection.isEmpty else { return false }
        let fragment = viewModel.model.document.slice(selection)
        pasteboard.setItems([[
            UTType.html.identifier: Data(fragment.html.utf8),
            UTType.utf8PlainText.identifier: fragment.plainText,
        ]])
        if cut {
            perform { $0.replaceText("") }
        }
        return true
    }

    func traitsDidChange() {
        rerender()
    }

    var actionStates: [ComposerAction: ActionState] { viewModel.actionStates }
    var canUndo: Bool { viewModel.actionStates[.undo] == .enabled }
    var canRedo: Bool { viewModel.actionStates[.redo] == .enabled }

    func undo() { apply(.undo) }
    func redo() { apply(.redo) }
}

extension NSRange {
    init(_ range: TextRange) {
        self.init(location: range.start, length: range.length)
    }
}

extension TextRange {
    init(_ range: NSRange) {
        self.init(start: range.location, end: range.location + range.length)
    }
}
#endif
