/// A formatting or history command, as shown in a composer toolbar.
public enum ComposerAction: String, CaseIterable, Hashable, Sendable {
    case bold
    case italic
    case underline
    case strikethrough
    case inlineCode
    case spoiler
    case orderedList
    case unorderedList
    case indent
    case unindent
    case quote
    case codeBlock
    /// Turns paragraphs into headings of a level, or back into normal paragraphs.
    /// See also ``heading(level:)``.
    case heading1
    case heading2
    case heading3
    case heading4
    case heading5
    case heading6
    /// Reflects ``LinkAction``: reversed inside a link, disabled where links
    /// are not allowed. Applying it does nothing; use ``ComposerModel/setLink(_:)``.
    case link
    case undo
    case redo

    /// The inline format the action toggles, if it is an inline action.
    public var inlineFormat: InlineFormat? {
        switch self {
        case .bold: .bold
        case .italic: .italic
        case .underline: .underline
        case .strikethrough: .strikethrough
        case .inlineCode: .inlineCode
        case .spoiler: .spoiler
        default: nil
        }
    }

    private static let headings: [ComposerAction] = [.heading1, .heading2, .heading3, .heading4, .heading5, .heading6]

    /// The action that toggles a heading of `level`, from 1 to 6. Other values
    /// are moved into that range.
    public static func heading(level: Int) -> ComposerAction {
        headings[min(max(level, 1), 6) - 1]
    }

    /// The heading level the action toggles, if it is a heading action.
    public var headingLevel: Int? {
        Self.headings.firstIndex(of: self).map { $0 + 1 }
    }
}

/// Whether an action can be applied at the current selection.
public enum ActionState: Hashable, Sendable {
    /// The action can be applied.
    case enabled
    /// The format is already active; applying the action removes it.
    case reversed
    /// The action does not apply here.
    case disabled
}

/// What changed after a call to ``ComposerModel``.
public struct ComposerUpdate: Equatable, Sendable {
    public enum TextUpdate: Equatable, Sendable {
        /// The content and the selection are unchanged.
        case keep
        /// Only the selection changed.
        case select(TextRange)
        /// The content changed. Render `document` and apply `selection`.
        case replaceAll(Document, selection: TextRange)
    }

    public var textUpdate: TextUpdate
    /// The state of every action after the change.
    public var actionStates: [ComposerAction: ActionState]
    /// What a link button should offer at the new selection.
    public var linkAction: LinkAction
    /// The suggestion being typed at the cursor, if any.
    public var suggestion: SuggestionPattern?
}

/// What a link button should do at the current selection.
public enum LinkAction: Hashable, Sendable {
    /// Ask for a URL and the text to show (nothing, or only whitespace, is selected).
    case createWithText
    /// Ask for a URL to apply to the selected text.
    case create
    /// The selection touches a link to `url`: offer to edit or remove it.
    case edit(url: String)
    /// Links can't be added here (code, or a selection containing a mention or a custom emoji).
    case disabled
}

/// What triggers a suggestion.
public enum SuggestionKey: Hashable, Sendable {
    /// `@`: users, and `@room`.
    case at
    /// `#`: rooms.
    case hash
    /// `/`: commands. Only at the very start of the message.
    case slash
    /// `:`: emoji.
    case colon
    /// A prefix registered in ``ComposerModel/customSuggestionPatterns``.
    case custom(String)

    /// The text that starts the suggestion.
    public var prefix: String {
        switch self {
        case .at: "@"
        case .hash: "#"
        case .slash: "/"
        case .colon: ":"
        case .custom(let prefix): prefix
        }
    }
}

/// A suggestion being typed, such as `@ali` or `/sh`.
public struct SuggestionPattern: Hashable, Sendable {
    public var key: SuggestionKey
    /// What follows the key, e.g. `ali` for `@ali`.
    public var text: String
    /// The range of the whole word, key included.
    public var range: TextRange

    public init(key: SuggestionKey, text: String, range: TextRange) {
        self.key = key
        self.text = text
        self.range = range
    }
}
