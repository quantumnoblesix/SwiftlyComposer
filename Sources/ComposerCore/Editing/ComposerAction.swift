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
}
