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
    public var isMaximised = false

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

    /// The look of the text inside the field; the same as `theme.text`.
    public var style: ComposerStyle {
        get { theme.text }
        set { theme.text = newValue }
    }

    public var mentionRenderer: any MentionRenderer {
        didSet { sync.rerender() }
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
            suggestion = isPlainTextMode ? nil : model.suggestionPattern
        }
    }

    /// The text view. Use it for things the view model doesn't cover, such as
    /// `inputAccessoryView` or `returnKeyType`.
    @ObservationIgnored public let textView: ComposerTextView
    @ObservationIgnored lazy var sync = TextViewSync(viewModel: self)

    /// The measured height of the content, which drives the view's size.
    var contentHeight: CGFloat = 0

    public init(
        theme: ComposerTheme = .standard,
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

    /// Who the content mentions, for `m.mentions`.
    public var mentionsState: MentionsState {
        isPlainTextMode
            ? Document(markdown: plainText, mentionDetector: model.mentionDetector).mentionsState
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

    /// Empties the composer, e.g. after sending.
    public func clear() {
        if isPlainTextMode {
            sync.setPlainText("")
        }
        sync.perform { $0.clear() }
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
        sync.perform { $0.insertMention(mention, replacing: suggestion) }
    }

    public func insertAtRoomMention(replacing suggestion: SuggestionPattern? = nil) {
        sync.perform { $0.insertAtRoomMention(replacing: suggestion) }
    }

    public func replaceText(of suggestion: SuggestionPattern, with text: String, appendSpace: Bool = true) {
        sync.perform { $0.replaceText(of: suggestion, with: text, appendSpace: appendSpace) }
    }

    public func setCommand(_ name: String) {
        sync.perform { $0.setCommand(name) }
    }

    // MARK: - Focus

    public func focus() {
        textView.becomeFirstResponder()
    }

    public func unfocus() {
        textView.resignFirstResponder()
    }

    // MARK: - Size

    /// The height for a width: the content's height between ``minHeight`` and
    /// ``maxCompressedHeight``, or ``maxExpandedHeight`` when maximised.
    func height(forWidth width: CGFloat) -> CGFloat {
        if isMaximised { return maxExpandedHeight }
        let fitting = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return min(max(ceil(fitting), minHeight), maxCompressedHeight)
    }
}
#endif
