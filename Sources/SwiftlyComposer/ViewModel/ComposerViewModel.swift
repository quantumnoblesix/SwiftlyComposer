#if canImport(UIKit)
import Observation
import UIKit

/// The state and commands of a composer, shared by ``ComposerView`` and the
/// host app's toolbar, suggestion list and send button.
@MainActor
@Observable
public final class ComposerViewModel {
    /// The editing engine. Change it through the view model's methods.
    public internal(set) var model: ComposerModel

    /// The state of every toolbar action at the selection.
    public internal(set) var actionStates: [ComposerAction: ActionState] = [:]
    /// What a link button should offer at the selection.
    public internal(set) var linkAction: LinkAction = .createWithText
    /// The suggestion being typed (`@ali`, `/sh`, `:smi`), if any.
    public internal(set) var suggestion: SuggestionPattern?
    /// Whether the composer shows nothing, so the placeholder is visible.
    public internal(set) var isEmpty = true
    public internal(set) var isFocused = false

    /// The Markdown being edited in plain-text mode.
    public internal(set) var plainText = ""

    /// Shows the content as editable Markdown source. Switching back parses
    /// it into rich text (and clears the undo history).
    public var isPlainTextMode = false {
        didSet {
            guard isPlainTextMode != oldValue else { return }
            sync.plainTextModeDidChange()
        }
    }

    /// Grows the composer to ``maxExpandedHeight``.
    public var isMaximised = false {
        didSet { if isMaximised != oldValue { sync.finishAutocorrection() } }
    }

    public var minHeight: CGFloat
    public var maxCompressedHeight: CGFloat
    public var maxExpandedHeight: CGFloat

    /// The look of the composer: text, chrome, icons and strings.
    public var theme: ComposerTheme {
        didSet {
            textView.formatTitles = theme.strings.formatMenuTitles
            sync.rerender()
        }
    }

    /// The look of the text inside the field: `theme.text`, with the app's
    /// font if the theme doesn't choose one.
    public var style: ComposerStyle {
        get { theme.text.resolved(environmentFont: environmentFont) }
        set { theme.text = newValue }
    }

    /// The theme as drawn, with the app's font in place of fonts the theme doesn't choose.
    var resolvedTheme: ComposerTheme {
        theme.resolved(environmentFont: environmentFont)
    }

    /// The font the app set with SwiftUI's `font(_:)` around the composer (iOS 26 and later).
    var environmentFont: UIFont? {
        didSet {
            guard environmentFont != oldValue, !theme.text.isFontCustomised else { return }
            sync.rerender()
        }
    }

    public var mentionRenderer: any MentionRenderer {
        didSet { sync.rerender() }
    }

    /// Draws custom emoji. Use ``ImageCustomEmojiRenderer`` with your image loader;
    /// until it has an image, an emoji shows as its `:shortcode:`.
    public var customEmojiRenderer: any CustomEmojiRenderer = ImageCustomEmojiRenderer() {
        didSet { sync.rerender() }
    }

    /// How links are recognised as mentions when content is loaded or pasted, in
    /// order. ``MentionRule/defaults`` (Matrix permalinks) unless set; append your own
    /// rules to keep them, or replace the list. Setting it replaces ``mentionDetector``.
    ///
    /// ```swift
    /// composer.mentionRules.append(.urlPrefix("https://chat.example.com/u/", kind: .user))
    /// ```
    public var mentionRules: [MentionRule] = MentionRule.defaults {
        didSet { mentionDetector = MentionRules(mentionRules) }
    }

    /// Turns permalinks into mentions when content is loaded.
    public var mentionDetector: (any MentionDetector)? {
        get { model.mentionDetector }
        set { model.mentionDetector = newValue }
    }

    /// Extra prefixes that start a suggestion, e.g. `["!"]`.
    public var customSuggestionPatterns: [String] {
        get { model.customSuggestionPatterns }
        set {
            model.customSuggestionPatterns = newValue
            suggestion = offered(model.suggestionPattern)
        }
    }

    /// Whether users and rooms can be mentioned. When `false`, typing `@` or `#` suggests
    /// nothing, mentions can't be inserted and ``mentionsState`` stays empty, so nobody is
    /// notified. Commands, emoji and custom suggestions still work.
    public var allowsMentions = true {
        didSet {
            guard allowsMentions != oldValue else { return }
            suggestion = offered(model.suggestionPattern)
        }
    }

    /// The suggestion to show for what is typed, if the app allows it.
    func offered(_ suggestion: SuggestionPattern?) -> SuggestionPattern? {
        guard !isPlainTextMode, let suggestion else { return nil }
        if !allowsMentions, suggestion.key == .at || suggestion.key == .hash { return nil }
        return suggestion
    }

    // MARK: Composer bar state

    /// Whether the message is new, a reply or an edit; ``ComposerBar`` shows a banner for replies and edits.
    public internal(set) var mode: ComposerMode = .newMessage

    /// Shows the formatting toolbar in ``ComposerBar``.
    public var isFormattingToolbarVisible = false

    /// What Return on the software keyboard does. With `.send`, Shift-Return
    /// on a hardware keyboard still starts a new paragraph.
    public var returnKeyBehavior: ReturnKeyBehavior = .newline {
        didSet { textView.returnKeyBehavior = returnKeyBehavior }
    }

    /// The most characters a message may have; ``ComposerBar`` shows a counter near it.
    public var characterLimit: Int? {
        get { model.characterLimit }
        set { model.characterLimit = newValue }
    }

    /// The number of characters written, as counted against ``characterLimit``.
    public var characterCount: Int { isPlainTextMode ? plainText.count : model.characterCount }

    /// Whether there are more characters than ``characterLimit`` allows, e.g. in a long
    /// message loaded to edit it. It can't be sent until it is shorter.
    public var isOverCharacterLimit: Bool { characterLimit.map { characterCount > $0 } ?? false }

    /// Set to `false` while the app can't send (for example, the room is read-only).
    public var isSendingAllowed = true

    /// Markdown shortcuts converted while typing; `[]` for manual formatting only.
    public var autoFormatting: AutoFormatting {
        get { model.autoFormatting }
        set { model.autoFormatting = newValue }
    }

    // MARK: Attachments and link previews

    /// Collects picked, pasted and dropped files in a tray above the text, to send them
    /// together with a caption as ``ComposerMessage/attachments(_:caption:mentions:mode:)``.
    /// Without it, ``ComposerBar/onAttachments(_:)`` receives files as soon as they are picked.
    ///
    /// ```swift
    /// composer.attachmentQueue = ComposerAttachmentQueue(maximumItemCount: 10)
    /// ```
    /// The files stay in the queue while a message is edited; ``clear()`` removes them.
    public var attachmentQueue: ComposerAttachmentQueue?

    /// Loads a preview of the first link in the message. `nil` (the default) loads nothing,
    /// because loading a page tells its site the user's IP address and what they are
    /// writing; see ``ComposerLinkPreviewProvider``. The preview is sent as
    /// ``ComposerSendDetails/linkPreview``.
    @ObservationIgnored public var linkPreviewProvider: (any ComposerLinkPreviewProvider)? {
        didSet {
            linkPreviews.provider = linkPreviewProvider
            updateLinkPreviews()
        }
    }
    /// The preview of the message's first link.
    @ObservationIgnored public let linkPreviews = ComposerLinkPreviewModel()

    /// Whether Writing Tools may rewrite the message, where the device has them. Mentions,
    /// code, links and spoilers are left alone.
    public var allowsWritingTools: Bool {
        get { textView.allowsWritingTools }
        set { textView.allowsWritingTools = newValue }
    }

    // MARK: Voice messages

    /// Records voice messages; ``ComposerBar`` shows a microphone button while
    /// the field is empty when it is set. Use ``AudioRecorder`` or your own.
    @ObservationIgnored public var voiceRecorder: (any VoiceMessageRecorder)? {
        didSet { hasVoiceRecorder = voiceRecorder != nil }
    }
    /// Whether a recorder is set (observable mirror of ``voiceRecorder``).
    public internal(set) var hasVoiceRecorder = false
    /// How the microphone button records. `.hold` (the default) works like WhatsApp and
    /// Telegram: a tap records hands-free, holding records until release. `.tap` only taps.
    public var voiceRecordingGesture: VoiceRecordingGesture = .hold
    /// Whether a held recording was locked to continue hands-free.
    public internal(set) var isVoiceRecordingLocked = false
    /// Whether the microphone has been held longer than a tap, so the hold controls
    /// show (a tap records hands-free without them flashing first).
    var isVoiceHoldShown = false
    /// While holding to record: how far the finger moved towards cancelling (0–1) and locking (0–1).
    var voiceCancelProgress: CGFloat = 0
    var voiceLockProgress: CGFloat = 0
    /// Recording stops by itself after this long.
    public var maximumVoiceMessageDuration: TimeInterval = 300
    public internal(set) var voiceState: VoiceRecordingState = .idle {
        didSet {
            switch voiceState {
            // The audio is gone or about to change.
            case .idle, .recording: resetVoiceTranscription()
            case .paused, .preview: break
            }
        }
    }
    /// Offers to transcribe a recording before sending it; the text goes with the message as
    /// ``VoiceMessage/transcript``. Use ``OnDeviceVoiceTranscriber`` or your own.
    public var voiceTranscriber: (any VoiceTranscribing)?
    /// The language spoken in voice messages, for ``voiceTranscriber``.
    public var voiceTranscriptionLocale = Locale.current
    /// The transcription of the current recording.
    public internal(set) var voiceTranscription: VoiceTranscriptionState = .none
    @ObservationIgnored var voiceTranscriptionTask: Task<Void, Never>?
    /// How long the current recording is.
    public internal(set) var voiceElapsed: TimeInterval = 0
    /// Recent input levels for the live waveform, oldest first (about 20 a second).
    public internal(set) var voiceLevels: [Float] = []
    /// The last recording error, e.g. a denied microphone; ``ComposerBar`` shows an alert.
    public var voiceError: VoiceRecordingError?
    @ObservationIgnored var voiceTicker: Task<Void, Never>?
    /// The tap felt when recording starts; replaced in tests.
    @ObservationIgnored var playRecordingStartHaptic: @MainActor () -> Void = {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    @ObservationIgnored let voicePlayer = VoicePlayer()

    /// Receives messages from ``send()``; ``ComposerBar`` sets it from its `onSend`.
    @ObservationIgnored public var onSend: ((ComposerMessage) -> Void)?
    /// Receives messages instead of ``onSend``, with how to deliver them and their link preview.
    /// The send button offers sending silently or later only with it.
    @ObservationIgnored public var onSendWithDetails: ((ComposerMessage, ComposerSendDetails) -> Void)?

    /// Sends voice messages instead of ``onSend``, keeping the recording on screen until
    /// it returns; if it throws, the recording can be sent again.
    /// ``ComposerBar/onSendVoiceMessage(_:)-((VoiceMessage,ComposerMode)->Void)`` sets it.
    @ObservationIgnored public var onSendVoiceMessage: ((VoiceMessage, ComposerMode) async throws -> Void)?
    /// Like ``onSendVoiceMessage``, which it replaces, with how to deliver the message.
    @ObservationIgnored public var onSendVoiceMessageWithDelivery: ((VoiceMessage, ComposerMode, ComposerDelivery) async throws -> Void)?
    /// Whether a voice message is being sent.
    public internal(set) var isSendingVoiceMessage = false

    /// Called after every change of the content, e.g. to send typing notifications.
    /// Read ``isEmpty``, ``content`` or ``draft`` from it.
    @ObservationIgnored public var onContentChange: (() -> Void)?

    /// Called for Up Arrow on a hardware keyboard while nothing is typed; start editing
    /// the user's last message from it. ``ComposerBar/onEditLastMessage(_:)`` sets it.
    @ObservationIgnored public var onEditLastMessage: (() -> Void)?

    /// The content before editing started, restored by ``cancelMode()``.
    @ObservationIgnored private var draftBeforeEditing: ComposerDraft?
    /// The Markdown of the message being edited, to tell whether it changed.
    private var originalEditMarkdown: String?

    /// The text view. Use it for things the view model doesn't cover, such as
    /// `inputAccessoryView` or `returnKeyType`.
    @ObservationIgnored public let textView: ComposerTextView
    @ObservationIgnored lazy var sync = TextViewSync(viewModel: self)

    /// The measured height of the content, which drives the view's size.
    var contentHeight: CGFloat = 0
    /// How far the expand handle is dragged, negative upwards; 0 when it isn't.
    var expansionDrag: CGFloat = 0 {
        didSet { if oldValue == 0, expansionDrag != 0 { sync.finishAutocorrection() } }
    }
    /// Bumped when the text's layout changes without its height changing in
    /// ``contentHeight``'s terms (the room for the button row), so the view measures again.
    var layoutRevision = 0

    public init(
        theme: ComposerTheme = .default,
        mentionRenderer: any MentionRenderer = PillMentionRenderer(),
        minHeight: CGFloat = 22,
        maxCompressedHeight: CGFloat = 200,
        maxExpandedHeight: CGFloat = 300
    ) {
        self.model = ComposerModel()
        self.theme = theme
        self.mentionRenderer = mentionRenderer
        self.minHeight = minHeight
        self.maxCompressedHeight = maxCompressedHeight
        self.maxExpandedHeight = maxExpandedHeight
        self.textView = ComposerTextView()
        textView.delegate = sync
        textView.handler = sync
        textView.formatTitles = theme.strings.formatMenuTitles
        textView.returnKeyBehavior = returnKeyBehavior
        sync.render(model.setContent(Document()))
    }

    // MARK: - Content

    /// What to send: Markdown for the `body` and HTML for the `formatted_body`.
    public var content: ComposerContent {
        if isPlainTextMode {
            let document = Document(markdown: plainText, mentionDetector: model.mentionDetector)
            return ComposerContent(markdown: document.messageMarkdown, html: document.messageHTML)
        }
        return model.content
    }

    /// Who the content mentions, for `m.mentions`. Empty while ``allowsMentions`` is `false`.
    public var mentionsState: MentionsState {
        guard allowsMentions else { return MentionsState() }
        return isPlainTextMode
            ? Document(markdown: plainText, mentionDetector: model.mentionDetector).mentionsState(using: model.mentionDetector)
            : model.mentionsState
    }

    public func setContent(html: String) {
        isPlainTextMode = false
        sync.perform { $0.setContent(html: html) }
    }

    public func setContent(markdown: String) {
        isPlainTextMode = false
        sync.perform { $0.setContent(markdown: markdown) }
    }

    /// Empties the composer, including the ``attachmentQueue``.
    public func clear() {
        attachmentQueue?.removeAll()
        clearText()
    }

    private func clearText() {
        if isPlainTextMode {
            sync.setPlainText("")
        }
        sync.perform { $0.clear() }
    }

    func contentDidChange() {
        updateLinkPreviews()
        onContentChange?()
    }

    private func updateLinkPreviews() {
        guard linkPreviewProvider != nil else { return }
        let document = isPlainTextMode ? Document(markdown: plainText, mentionDetector: model.mentionDetector) : model.document
        linkPreviews.update(links: document.previewableLinks)
    }

    // MARK: - Formatting

    public func apply(_ action: ComposerAction) {
        sync.apply(action)
    }

    public func setLink(_ url: String) {
        sync.perform { $0.setLink(url) }
    }

    public func setLink(_ url: String, text: String) {
        sync.perform { $0.setLink(url, text: text) }
    }

    public func removeLinks() {
        sync.perform { $0.removeLinks() }
    }

    // MARK: - Mentions and suggestions

    public func insertMention(_ mention: Mention, replacing suggestion: SuggestionPattern? = nil) {
        guard allowsMentions else { return }
        sync.perform { $0.insertMention(mention, replacing: suggestion) }
    }

    /// Inserts a custom emoji, e.g. one picked for a typed `:par`.
    public func insertCustomEmoji(_ emoji: CustomEmoji, replacing suggestion: SuggestionPattern? = nil) {
        sync.perform { $0.insertCustomEmoji(emoji, replacing: suggestion) }
    }

    public func insertAtRoomMention(replacing suggestion: SuggestionPattern? = nil) {
        guard allowsMentions else { return }
        sync.perform { $0.insertAtRoomMention(replacing: suggestion) }
    }

    public func replaceText(of suggestion: SuggestionPattern, with text: String, appendSpace: Bool = true) {
        sync.perform { $0.replaceText(of: suggestion, with: text, appendSpace: appendSpace) }
    }

    /// Completes a typed suggestion, e.g. with a row chosen from a suggestion list.
    public func complete(_ suggestion: SuggestionPattern, with completion: ComposerSuggestionItem.Completion) {
        switch completion {
        case .mention(let mention): insertMention(mention, replacing: suggestion)
        case .atRoom: insertAtRoomMention(replacing: suggestion)
        case .text(let text): replaceText(of: suggestion, with: text)
        case .customEmoji(let emoji): insertCustomEmoji(emoji, replacing: suggestion)
        case .command(let name): setCommand(name)
        case .custom(let run): run(self, suggestion)
        }
    }

    /// Completes what is being typed with a row of the suggestion list.
    func completeSuggestion(with item: ComposerSuggestionItem) {
        guard let suggestion, let completion = item.completion else { return }
        complete(suggestion, with: completion)
    }

    public func setCommand(_ name: String) {
        sync.perform { $0.setCommand(name) }
    }

    // MARK: - Reply, edit and send

    /// Replies to a message; the bar shows a banner until sending or ``cancelMode()``.
    /// A voice message being recorded is kept, and becomes the reply.
    public func startReply(_ reply: ComposerReply) {
        guard !isSendingVoiceMessage else { return }
        if case .edit = mode { cancelMode() }
        mode = .reply(reply)
        if voiceState == .idle { focus() }
    }

    /// Fills in the message being replied to once it is loaded. Does nothing if the
    /// composer no longer replies to the message with that `id`.
    public func updateReply(_ reply: ComposerReply) {
        guard case .reply(let current) = mode, current.id == reply.id else { return }
        mode = .reply(reply)
    }

    /// Edits a message or caption: sets the current draft aside, with its reply, and loads
    /// `html` into the composer. Sending or cancelling brings the draft back. A voice
    /// message being recorded is deleted.
    public func startEditing(_ edit: ComposerEdit, html: String) {
        guard !isSendingVoiceMessage else { return }
        if voiceState != .idle { deleteVoiceRecording() }
        if case .edit = mode {} else { draftBeforeEditing = draft }
        mode = .edit(edit)
        setContent(html: html)
        originalEditMarkdown = model.markdown
        focus()
    }

    /// Leaves reply or edit mode. Leaving an edit restores the draft from before it.
    public func cancelMode() {
        guard !isSendingVoiceMessage else { return }
        if case .edit = mode {
            finishEditing()
        } else {
            mode = .newMessage
        }
    }

    /// Leaves an edit and brings back what was being written before it.
    private func finishEditing() {
        restore(draftBeforeEditing ?? ComposerDraft(html: nil, markdown: ""))
    }

    /// Whether there is anything but whitespace.
    var hasText: Bool {
        (isPlainTextMode ? plainText : model.plainText).contains { !$0.isWhitespace }
    }

    /// Whether ``send()`` would send: there is text within ``characterLimit`` or an attachment,
    /// every attachment has loaded, sending is allowed and an edit has changed something.
    public var canSend: Bool {
        guard isSendingAllowed, !isOverCharacterLimit else { return false }
        if case .edit = mode {
            guard hasText else { return false }
            return (isPlainTextMode ? plainText : model.markdown) != originalEditMarkdown
        }
        guard let attachmentQueue else { return hasText }
        return !attachmentQueue.isLoading && (hasText || !attachmentQueue.readyAttachments.isEmpty)
    }

    /// Passes the content to ``onSend`` and empties the composer, or brings back the draft
    /// from before an edit. An unchanged edit just leaves edit mode. During a voice
    /// recording, finishes and sends it.
    public func send() {
        send(.standard)
    }

    /// Whether the app is told how to deliver what is sent now, so that it can be sent
    /// silently or later.
    var canDeliver: Bool {
        if voiceState != .idle {
            if onSendVoiceMessageWithDelivery != nil { return true }
            if onSendVoiceMessage != nil { return false }
        }
        return onSendWithDetails != nil
    }

    /// Sends like ``send()``, but silently or later. Does nothing if the app has no handler
    /// that receives the delivery, so that a message for later never goes out at once.
    public func send(_ delivery: ComposerDelivery) {
        guard delivery == .standard || canDeliver else { return }
        switch voiceState {
        case .preview(let voiceMessage):
            sendVoiceMessage(voiceMessage, delivery: delivery)
            return
        case .recording, .paused:
            Task { await stopAndSendVoiceRecording(delivery) }
            return
        case .idle:
            break
        }
        if case .edit = mode, !canSend, isSendingAllowed, !isOverCharacterLimit {
            cancelMode()
            return
        }
        guard canSend else { return }
        sync.commitInput()
        let isEditing = if case .edit = mode { true } else { false }
        let attachments = isEditing ? [] : attachmentQueue?.takeReadyAttachments() ?? []
        let message: ComposerMessage = if attachments.isEmpty {
            .text(content, mentions: mentionsState, mode: mode)
        } else {
            .attachments(attachments, caption: hasText ? content : ComposerContent(markdown: "", html: ""), mentions: mentionsState, mode: mode)
        }
        pass(message, ComposerSendDetails(delivery: delivery, linkPreview: linkPreviews.preview))
        if isEditing {
            finishEditing()
        } else {
            // Attachments that couldn't be loaded stay, to try again or remove.
            clearText()
            mode = .newMessage
        }
    }

    private func pass(_ message: ComposerMessage, _ details: ComposerSendDetails) {
        if let onSendWithDetails { onSendWithDetails(message, details) } else { onSend?(message) }
    }

    private func sendVoiceMessage(_ voiceMessage: VoiceMessage, delivery: ComposerDelivery) {
        guard isSendingAllowed, !isSendingVoiceMessage else { return }
        voicePlayer.stop()
        var voiceMessage = voiceMessage
        if case .finished(let text) = voiceTranscription { voiceMessage.transcript = text }
        let withDelivery = onSendVoiceMessageWithDelivery
        let withoutDelivery = onSendVoiceMessage
        guard withDelivery != nil || withoutDelivery != nil else {
            pass(.voice(voiceMessage, mode: mode), ComposerSendDetails(delivery: delivery))
            voiceState = .idle
            mode = .newMessage
            return
        }
        isSendingVoiceMessage = true
        let mode = mode
        Task { [voiceMessage] in
            do {
                if let withDelivery {
                    try await withDelivery(voiceMessage, mode, delivery)
                } else {
                    try await withoutDelivery?(voiceMessage, mode)
                }
                voiceState = .idle
                self.mode = .newMessage
            } catch {
                voicePlayer.load(voiceMessage.fileURL)
                voiceError = .sendingFailed
            }
            isSendingVoiceMessage = false
        }
    }

    // MARK: - Drafts

    /// The content as a draft to save, e.g. when leaving the screen, with the reply or edit
    /// in progress and what an edit set aside.
    public var draft: ComposerDraft {
        var draft = isPlainTextMode
            ? ComposerDraft(html: nil, markdown: plainText, mode: mode)
            : ComposerDraft(html: model.document.isEmpty && model.document.paragraphs.count == 1 ? nil : model.html, markdown: model.markdown, mode: mode)
        if case .edit = mode {
            draft.originalMarkdown = originalEditMarkdown
            draft.setAside = draftBeforeEditing.map { saved in
                let reply: ComposerReply? = if case .reply(let reply) = saved.mode { reply } else { nil }
                return ComposerDraft.SetAside(html: saved.html, markdown: saved.markdown, reply: reply)
            }
        }
        return draft
    }

    /// Loads a saved draft, returning to its reply or edit. The keyboard isn't opened.
    public func restore(_ draft: ComposerDraft) {
        mode = draft.mode
        originalEditMarkdown = nil
        draftBeforeEditing = nil
        if case .edit = draft.mode {
            originalEditMarkdown = draft.originalMarkdown
            draftBeforeEditing = draft.setAside.map { saved in
                ComposerDraft(html: saved.html, markdown: saved.markdown, mode: saved.reply.map(ComposerMode.reply) ?? .newMessage)
            }
        }
        if let html = draft.html {
            setContent(html: html)
        } else {
            setContent(markdown: draft.markdown)
        }
    }

    // MARK: - Focus

    public func focus() {
        textView.becomeFirstResponder()
    }

    public func unfocus() {
        textView.resignFirstResponder()
    }

    // MARK: - Size

    /// How tall the text is at `width`, measured apart from the text view (so without
    /// the room kept for the button row).
    func textHeight(forWidth width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let bounds = textView.attributedText.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        return ceil(bounds.height)
    }

    /// Room kept below the text for the bar's buttons, or 0 when they sit beside it.
    func setBottomButtonRow(_ height: CGFloat) {
        guard textView.bottomButtonRow != height else { return }
        textView.bottomButtonRow = height
        layoutRevision &+= 1
        sync.updateContentHeight()
    }

    /// The height for a width: the content's height between ``minHeight`` and
    /// ``maxCompressedHeight``, or ``maxExpandedHeight`` when maximised. It follows the
    /// finger while the expand handle is dragged.
    func height(forWidth width: CGFloat) -> CGFloat {
        if isMaximised, expansionDrag == 0 { return maxExpandedHeight }
        let fitting = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let compressed = min(max(ceil(fitting), minHeight), maxCompressedHeight)
        guard expansionDrag != 0 else { return compressed }
        let base = isMaximised ? maxExpandedHeight : compressed
        return min(max(base - expansionDrag, compressed), max(maxExpandedHeight, compressed))
    }
}
#endif
