/// A formatting or history command, as shown in a composer toolbar.
public enum ComposerAction: String, CaseIterable, Hashable, Sendable {
    case bold
    case italic
    case underline
    case strikethrough
    case inlineCode
    case orderedList
    case unorderedList
    case indent
    case unindent
    case quote
    case codeBlock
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
        default: nil
        }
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
    /// Links can't be added here (code, or a selection containing a mention).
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
