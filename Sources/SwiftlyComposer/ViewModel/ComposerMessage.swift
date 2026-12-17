#if canImport(UIKit)
import Foundation

/// What the user is writing: a new message, a reply or an edit.
public enum ComposerMode: Equatable, Sendable {
    case newMessage
    case reply(ComposerReply)
    case edit(ComposerEdit)
}

/// The message being replied to, as shown in the reply banner.
public struct ComposerReply: Equatable, Sendable {
    /// The app's identifier of the message, e.g. a Matrix event ID.
    public var id: String
    public var senderName: String
    /// A short preview of the message.
    public var preview: String
    /// Whether the reply goes into a thread.
    public var isThreaded: Bool

    public init(id: String, senderName: String, preview: String, isThreaded: Bool = false) {
        self.id = id
        self.senderName = senderName
        self.preview = preview
        self.isThreaded = isThreaded
    }
}

/// The message being edited.
public struct ComposerEdit: Equatable, Sendable {
    /// The app's identifier of the message, e.g. a Matrix event ID.
    public var id: String

    public init(id: String) {
        self.id = id
    }
}

/// What the composer sends.
public enum ComposerMessage: Sendable {
    /// A text message with its Markdown and HTML, who it mentions, and whether it is a reply or an edit.
    case text(ComposerContent, mentions: MentionsState, mode: ComposerMode)
    /// A recorded voice message, and whether it is a reply.
    case voice(VoiceMessage, mode: ComposerMode)
}

/// Saved content of the composer.
public struct ComposerDraft: Codable, Hashable, Sendable {
    /// Editor HTML for rich content, or `nil` for Markdown typed in plain-text mode.
    public var html: String?
    public var markdown: String

    public init(html: String?, markdown: String) {
        self.html = html
        self.markdown = markdown
    }

    public var isEmpty: Bool { markdown.isEmpty && (html?.isEmpty ?? true) }
}

/// What Return on the software keyboard does.
public enum ReturnKeyBehavior: Sendable {
    /// Start a new paragraph.
    case newline
    /// Send the message.
    case send
}
#endif
