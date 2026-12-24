#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers

/// Receives the text view events that the composer handles itself.
@MainActor
protocol ComposerTextViewHandler: AnyObject {
    func apply(_ action: ComposerAction)
    func inputDidCommit()
    func handleReturn() -> Bool
    func insertNewline()
    func handleEscape() -> Bool
    var sendsWithCommandReturn: Bool { get }
    func send()
    var canEditLastMessage: Bool { get }
    func editLastMessage()
    /// Whether Up, Down, Tab, Return and Escape belong to the suggestion list.
    var isChoosingSuggestion: Bool { get }
    func moveSuggestionHighlight(by offset: Int)
    func chooseSuggestion() -> Bool
    var canEditLink: Bool { get }
    func editLink()
    func handleBackspaceAtParagraphStart() -> Bool
    func paste(from pasteboard: UIPasteboard)
    func copySelection(to pasteboard: UIPasteboard, cut: Bool) -> Bool
    func traitsDidChange()
    var actionStates: [ComposerAction: ActionState] { get }
    var canUndo: Bool { get }
    var canRedo: Bool { get }
    func undo()
    func redo()
}

/// The TextKit 2 text view behind the composer.
///
/// It draws list markers and block decorations through
/// a custom TextKit layout fragment, routes ⌘B/⌘I/⌘U, undo, copy and paste to the
/// composer model, and offers custom key commands.
public final class ComposerTextView: UITextView {
    weak var handler: ComposerTextViewHandler?

    var composerKeyCommands: [ComposerKeyCommand] = []

    /// With `.send`, Return sends and Shift-Return starts a new paragraph.
    var returnKeyBehavior: ReturnKeyBehavior = .newline {
        didSet {
            returnKeyType = returnKeyBehavior == .send ? .send : .default
            if isFirstResponder { reloadInputViews() }
        }
    }
    /// Receives pasted and dropped images, videos and files. Text is always pasted into the composer.
    var pasteHandler: (([NSItemProvider]) -> Void)?
    var isPlainTextMode = false {
        didSet { updateWritingToolsOptions() }
    }

    /// Whether Writing Tools may rewrite and proofread the message, where the device has
    /// them. Mentions, code and links are left alone.
    public var allowsWritingTools = true {
        didSet { writingToolsBehavior = allowsWritingTools ? .default : .none }
    }

    /// Receives Genmoji, stickers and images that the keyboard inserts, so the app can send
    /// them; a message's text can't hold them. Pasted and dropped images come here too when
    /// nothing else takes pasted files. The keyboard offers Genmoji only while this is set.
    public var insertedImageHandler: ((ComposerInsertedImage) -> Void)? {
        didSet {
            guard (insertedImageHandler != nil) != (oldValue != nil) else { return }
            supportsAdaptiveImageGlyph = insertedImageHandler != nil
            if isFirstResponder { reloadInputViews() }
        }
    }
    /// While text is dragged within this view, a mention's picture isn't a new image.
    private var isMovingOwnText = false

    let trailingDecorationView = TrailingDecorationView()
    private let layoutDelegate = ComposerLayoutManagerDelegate()
    private lazy var richUndoManager = ComposerUndoManager(textView: self)
    private let plainUndoManager = UndoManager()

    init() {
        // A text view created in code without a text container uses TextKit 2.
        super.init(frame: .zero, textContainer: nil)
        textLayoutManager?.delegate = layoutDelegate
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        backgroundColor = .clear
        allowsEditingTextAttributes = true
        adjustsFontForContentSizeCategory = true
        supportsAdaptiveImageGlyph = false
        updateWritingToolsOptions()
        textDropDelegate = self
        addSubview(trailingDecorationView)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) { (view: ComposerTextView, _) in
            view.handler?.traitsDidChange()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Results may carry inline formatting. Lists aren't allowed, because the composer draws
    /// its markers instead of keeping them in the text, and it has no tables.
    private func updateWritingToolsOptions() {
        allowedWritingToolsResultOptions = isPlainTextMode ? [.plainText] : [.plainText, .richText]
    }

    // MARK: - Layout

    var trailingDecoration: BlockDecoration? {
        didSet {
            trailingDecorationView.decoration = trailingDecoration
            setNeedsLayout()
        }
    }

    // MARK: - Room for buttons under the text

    /// Empty space kept below the text for buttons drawn over it, as the unified bar
    /// style does once text wraps: every line stays above the buttons.
    var bottomButtonRow: CGFloat = 0 {
        didSet {
            guard bottomButtonRow != oldValue else { return }
            textContainerInset.bottom = bottomButtonRow
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard trailingDecoration != nil else {
            trailingDecorationView.isHidden = true
            return
        }
        let caret = caretRect(for: endOfDocument)
        trailingDecorationView.isHidden = false
        trailingDecorationView.frame = CGRect(x: 0, y: caret.minY, width: textContainer.size.width, height: caret.height)
        sendSubviewToBack(trailingDecorationView)
    }

    // MARK: - Keyboard

    public override var keyCommands: [UIKeyCommand]? {
        let commands = composerKeyCommands.map { command in
            let keyCommand = UIKeyCommand(
                title: command.title ?? "",
                action: #selector(handleKeyCommand(_:)),
                input: command.input,
                modifierFlags: command.modifierFlags
            )
            keyCommand.wantsPriorityOverSystemBehavior = true
            return keyCommand
        }
        var builtIn: [UIKeyCommand] = []
        if returnKeyBehavior == .send {
            let newline = UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(handleShiftReturn))
            newline.wantsPriorityOverSystemBehavior = true
            builtIn.append(newline)
        }
        let isChoosingSuggestion = handler?.isChoosingSuggestion == true
        // While text is being composed, Escape belongs to the input method.
        if markedTextRange == nil {
            let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(handleEscapeKey))
            escape.wantsPriorityOverSystemBehavior = isChoosingSuggestion
            builtIn.append(escape)
        }
        if isChoosingSuggestion {
            for input in [UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow, "\t", "\r"] {
                let command = UIKeyCommand(input: input, modifierFlags: [], action: #selector(handleSuggestionKey(_:)))
                command.wantsPriorityOverSystemBehavior = true
                builtIn.append(command)
            }
        }
        if handler?.canEditLink == true {
            let link = UIKeyCommand(input: "k", modifierFlags: .command, action: #selector(handleCommandK))
            link.wantsPriorityOverSystemBehavior = true
            builtIn.append(link)
        }
        if handler?.sendsWithCommandReturn == true {
            let send = UIKeyCommand(input: "\r", modifierFlags: .command, action: #selector(handleCommandReturn))
            send.wantsPriorityOverSystemBehavior = true
            builtIn.append(send)
        }
        if handler?.canEditLastMessage == true {
            let edit = UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: #selector(handleUpArrow))
            edit.wantsPriorityOverSystemBehavior = true
            builtIn.append(edit)
        }
        // The app's own shortcuts win over the built-in ones.
        builtIn.removeAll { command in
            composerKeyCommands.contains { $0.input == command.input && $0.modifierFlags == command.modifierFlags }
        }
        return (super.keyCommands ?? []) + builtIn + commands
    }

    @objc private func handleCommandReturn() {
        handler?.send()
    }

    @objc private func handleUpArrow() {
        guard handler?.canEditLastMessage == true else { return }
        handler?.editLastMessage()
    }

    @objc private func handleSuggestionKey(_ keyCommand: UIKeyCommand) {
        switch keyCommand.input {
        case UIKeyCommand.inputUpArrow: handler?.moveSuggestionHighlight(by: -1)
        case UIKeyCommand.inputDownArrow: handler?.moveSuggestionHighlight(by: 1)
        case "\t": _ = handler?.chooseSuggestion()
        default:
            // The list may have closed since the key command was offered.
            if handler?.chooseSuggestion() != true { insertText("\n") }
        }
    }

    @objc private func handleCommandK() {
        handler?.editLink()
    }

    @objc private func handleShiftReturn() {
        handler?.insertNewline()
    }

    @objc private func handleEscapeKey() {
        _ = handler?.handleEscape()
    }

    @objc private func handleKeyCommand(_ keyCommand: UIKeyCommand) {
        composerKeyCommands.first {
            $0.input == keyCommand.input && $0.modifierFlags == keyCommand.modifierFlags
        }?.action()
    }

    // The keyboard asks the delegate first, which handles Return and paragraph
    // joins itself; these overrides cover input that skips the delegate, such
    // as programmatic `insertText(_:)`.

    public override func insertText(_ text: String) {
        // A lone placeholder for an image would be an invisible character.
        let cleaned = InsertedImages.removingPlaceholders(from: text)
        guard cleaned.isEmpty == text.isEmpty else { return }
        let text = cleaned
        if text == "\n", markedTextRange == nil, !isInsertingNewline, handler?.handleReturn() == true {
            return
        }
        super.insertText(text)
    }

    private var isInsertingNewline = false

    /// Inserts a newline without treating it as Return (plain-text mode with Return to send).
    func insertTextIgnoringReturnHandling(_ text: String) {
        isInsertingNewline = true
        defer { isInsertingNewline = false }
        insertText(text)
    }

    public override func deleteBackward() {
        if markedTextRange == nil, selectedRange.length == 0, handler?.handleBackspaceAtParagraphStart() == true {
            return
        }
        super.deleteBackward()
    }

    // MARK: - Genmoji, stickers and images

    public override func insert(_ adaptiveImageGlyph: NSAdaptiveImageGlyph, replacementRange: UITextRange) {
        guard insertedImageHandler != nil else { return }
        if !replacementRange.isEmpty { replace(replacementRange, withText: "") }
        deliver([ComposerInsertedImage(adaptiveImageGlyph)])
    }

    public override func insertAttributedText(_ string: NSAttributedString) {
        let (text, images) = InsertedImages.extract(from: string)
        if text.length > 0 || string.length == 0 { super.insertAttributedText(text) }
        deliver(images)
    }

    public override func replace(_ range: UITextRange, withAttributedText attributedText: NSAttributedString) {
        let (text, images) = InsertedImages.extract(from: attributedText)
        // An image that is refused leaves the text it would have replaced.
        if text.length > 0 || attributedText.length == 0 || insertedImageHandler != nil {
            super.replace(range, withAttributedText: text)
        }
        deliver(images)
    }

    /// Hands images taken out of the text to the app.
    func deliver(_ images: [ComposerInsertedImage]) {
        guard !isMovingOwnText, let insertedImageHandler else { return }
        images.forEach(insertedImageHandler)
    }

    /// Whether the app takes any of the pasted or dropped files.
    private func acceptsFiles(among providers: [NSItemProvider]) -> Bool {
        pasteHandler != nil && providers.contains(where: \.isComposerAttachment)
            || insertedImageHandler != nil && providers.contains(where: InsertedImages.isImage)
    }

    /// Hands pasted or dropped files to the app: to the paste handler, or images to the
    /// image handler without one.
    private func receiveFiles(_ providers: [NSItemProvider]) {
        if let pasteHandler {
            pasteHandler(providers)
        } else if insertedImageHandler != nil {
            // A drop's data can only be requested now, so loading starts before the task.
            let loads = providers.filter(InsertedImages.isImage).map(InsertedImages.startLoading)
            Task { [weak self] in
                for load in loads {
                    for await image in load { self?.insertedImageHandler?(image) }
                }
            }
        }
    }

    // MARK: - Composition and dictation

    /// While dictation shows its placeholder, the text is in flux; the model
    /// catches up once the result is in.
    private(set) var isAwaitingDictation = false

    public override func unmarkText() {
        super.unmarkText()
        handler?.inputDidCommit()
    }

    public override var insertDictationResultPlaceholder: Any {
        isAwaitingDictation = true
        return super.insertDictationResultPlaceholder
    }

    public override func removeDictationResultPlaceholder(_ placeholder: Any, willInsertResult: Bool) {
        super.removeDictationResultPlaceholder(placeholder, willInsertResult: willInsertResult)
        isAwaitingDictation = false
        handler?.inputDidCommit()
    }

    public override func dictationRecognitionFailed() {
        super.dictationRecognitionFailed()
        isAwaitingDictation = false
        handler?.inputDidCommit()
    }

    // MARK: - Formatting shortcuts (⌘B, ⌘I, ⌘U and the edit menu)

    public override func toggleBoldface(_ sender: Any?) {
        isPlainTextMode ? super.toggleBoldface(sender) : handler?.apply(.bold)
    }

    public override func toggleItalics(_ sender: Any?) {
        isPlainTextMode ? super.toggleItalics(sender) : handler?.apply(.italic)
    }

    public override func toggleUnderline(_ sender: Any?) {
        isPlainTextMode ? super.toggleUnderline(sender) : handler?.apply(.underline)
    }

    // MARK: - Edit menu

    /// Replaces UIKit's bold/italic/underline items with a "Format" submenu
    /// that covers every inline format and shows which ones are active.
    public override func editMenu(for textRange: UITextRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard !isPlainTextMode, let handler else {
            return super.editMenu(for: textRange, suggestedActions: suggestedActions)
        }
        let states = handler.actionStates
        let formats: [(ComposerAction, String, String)] = [
            (.bold, formatTitles.bold, "bold"),
            (.italic, formatTitles.italic, "italic"),
            (.underline, formatTitles.underline, "underline"),
            (.strikethrough, formatTitles.strikethrough, "strikethrough"),
            (.inlineCode, formatTitles.inlineCode, "chevron.left.forwardslash.chevron.right"),
            (.spoiler, formatTitles.spoiler, "eye.slash"),
        ]
        let actions = formats.map { action, title, symbol in
            let state = states[action] ?? .disabled
            return UIAction(
                title: title,
                image: UIImage(systemName: symbol),
                attributes: state == .disabled ? .disabled : [],
                state: state == .reversed ? .on : .off
            ) { [weak self] _ in
                self?.handler?.apply(action)
            }
        }
        let format = UIMenu(title: formatTitles.menu, image: UIImage(systemName: "textformat"), children: actions)
        let others = suggestedActions.filter { element in
            guard let menu = element as? UIMenu else { return true }
            return menu.identifier != .textStyle && menu.identifier != .format
        }
        return UIMenu(children: others + [format])
    }

    /// Titles of the edit menu's "Format" submenu.
    var formatTitles = FormatMenuTitles()

    // MARK: - Pasteboard

    public override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)) {
            let pasteboard = UIPasteboard.general
            return pasteboard.hasStrings || pasteboard.contains(pasteboardTypes: [UTType.html.identifier])
                || acceptsFiles(among: pasteboard.itemProviders)
        }
        if isPlainTextMode, [#selector(toggleBoldface(_:)), #selector(toggleItalics(_:)), #selector(toggleUnderline(_:))].contains(action) {
            return false
        }
        return super.canPerformAction(action, withSender: sender)
    }

    public override func paste(_ sender: Any?) {
        let pasteboard = UIPasteboard.general
        let providers = pasteboard.itemProviders
        if acceptsFiles(among: providers) {
            receiveFiles(providers)
            return
        }
        if isPlainTextMode {
            if let string = pasteboard.string { insertText(string) }
            return
        }
        handler?.paste(from: pasteboard)
    }

    public override func copy(_ sender: Any?) {
        if isPlainTextMode || handler?.copySelection(to: .general, cut: false) != true {
            super.copy(sender)
        }
    }

    public override func cut(_ sender: Any?) {
        if isPlainTextMode || handler?.copySelection(to: .general, cut: true) != true {
            super.cut(sender)
        }
    }

    // Stickers and paste buttons skip `paste(_:)`; UIKit would put their images in the text.

    public override func canPaste(_ itemProviders: [NSItemProvider]) -> Bool {
        let others = itemProviders.filter { !$0.isComposerAttachment }
        return acceptsFiles(among: itemProviders) || (!others.isEmpty && super.canPaste(others))
    }

    public override func paste(itemProviders: [NSItemProvider]) {
        let files = itemProviders.filter(\.isComposerAttachment)
        if !files.isEmpty { receiveFiles(files) }
        let others = itemProviders.filter { !$0.isComposerAttachment }
        if !others.isEmpty { super.paste(itemProviders: others) }
    }

    // MARK: - Undo

    /// Undo and redo (⌘Z, shake, three-finger gestures) go to the composer
    /// model's history. Plain-text mode uses UIKit's own undo.
    public override var undoManager: UndoManager? {
        isPlainTextMode ? plainUndoManager : richUndoManager
    }
}

// MARK: - Drops

/// Files go to the paste handler, or images to the image handler, and are refused without
/// one; the text view would otherwise insert images into the text, which a message can't hold.
extension ComposerTextView: UITextDropDelegate {
    public func textDroppableView(_ textDroppableView: UIView & UITextDroppable, proposalForDrop drop: any UITextDropRequest) -> UITextDropProposal {
        let providers = drop.dropSession.items.map(\.itemProvider)
        guard providers.contains(where: \.isComposerAttachment) else { return drop.suggestedProposal }
        // A file dragged from this view is the picture of a mention.
        guard !drop.isSameView, acceptsFiles(among: providers) else { return UITextDropProposal(operation: .forbidden) }
        let proposal = UITextDropProposal(operation: .copy)
        proposal.dropPerformer = .delegate
        return proposal
    }

    public func textDroppableView(_ textDroppableView: UIView & UITextDroppable, willPerformDrop drop: any UITextDropRequest) {
        isMovingOwnText = drop.isSameView
        let attachments = drop.dropSession.items.map(\.itemProvider).filter(\.isComposerAttachment)
        if !attachments.isEmpty { receiveFiles(attachments) }
    }

    public func textDroppableView(_ textDroppableView: UIView & UITextDroppable, dropSessionDidEnd session: any UIDropSession) {
        isMovingOwnText = false
    }
}

/// Titles of the edit menu's "Format" submenu; set through ``ComposerStrings``.
struct FormatMenuTitles {
    var menu = "Format"
    var bold = "Bold"
    var italic = "Italic"
    var underline = "Underline"
    var strikethrough = "Strikethrough"
    var inlineCode = "Code"
    var spoiler = "Spoiler"
}

/// Forwards undo and redo to the composer model and ignores UIKit's own
/// undo registrations, which would otherwise duplicate the model's history.
final class ComposerUndoManager: UndoManager {
    private weak var textView: ComposerTextView?

    init(textView: ComposerTextView) {
        self.textView = textView
        super.init()
        disableUndoRegistration()
    }

    override var canUndo: Bool { MainActor.assumeIsolated { textView?.handler?.canUndo ?? false } }
    override var canRedo: Bool { MainActor.assumeIsolated { textView?.handler?.canRedo ?? false } }

    override func undo() {
        MainActor.assumeIsolated { textView?.handler?.undo() }
    }

    override func redo() {
        MainActor.assumeIsolated { textView?.handler?.redo() }
    }
}
#endif
