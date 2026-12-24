#if canImport(UIKit)
import Foundation

/// What the user is writing: a new message, a reply or an edit.
public enum ComposerMode: Hashable, Codable, Sendable {
    case newMessage
    case reply(ComposerReply)
    case edit(ComposerEdit)
}

/// The message being replied to, as shown in the reply banner.
public struct ComposerReply: Hashable, Codable, Sendable {
    /// The app's identifier of the message, e.g. a Matrix event ID.
    public var id: String
    public var senderName: String
    /// A short preview of the message.
    public var preview: String
    /// Whether the reply goes into a thread.
    public var isThreaded: Bool
    /// Whether the message is still being fetched, e.g. after restoring a draft; the
    /// banner shows a placeholder until ``ComposerViewModel/updateReply(_:)``.
    public var isLoading: Bool

    public init(id: String, senderName: String, preview: String, isThreaded: Bool = false, isLoading: Bool = false) {
        self.id = id
        self.senderName = senderName
        self.preview = preview
        self.isThreaded = isThreaded
        self.isLoading = isLoading
    }
}

/// The message being edited.
public struct ComposerEdit: Hashable, Codable, Sendable {
    /// What is being edited, which decides the banner's title.
    public enum Kind: String, Codable, Sendable {
        /// The text of a message.
        case message
        /// A new caption for a photo, video or file sent without one.
        case addCaption
        /// The caption of a photo, video or file.
        case editCaption
    }

    /// The app's identifier of the message, e.g. a Matrix event ID.
    public var id: String
    public var kind: Kind

    public init(id: String, kind: Kind = .message) {
        self.id = id
        self.kind = kind
    }
}

/// What the composer sends.
public enum ComposerMessage: Sendable {
    /// A text message with its Markdown and HTML, who it mentions, and whether it is a reply or an edit.
    case text(ComposerContent, mentions: MentionsState, mode: ComposerMode)
    /// A recorded voice message, and whether it is a reply.
    case voice(VoiceMessage, mode: ComposerMode)
    /// The files of the ``ComposerViewModel/attachmentQueue`` with their caption, which is
    /// empty when nothing was written. The files are the app's to move or delete; hand one
    /// back with ``ComposerAttachmentQueue/add(_:)`` if it can't be sent.
    case attachments([ComposerAttachment], caption: ComposerContent, mentions: MentionsState, mode: ComposerMode)
}

/// What goes with a message besides its content.
public struct ComposerSendDetails: Hashable, Sendable {
    /// Whether to send silently or later, as chosen from the send button's menu.
    public var delivery: ComposerDelivery
    /// The preview of the message's first link, if one was shown.
    public var linkPreview: ComposerLinkPreview?

    public init(delivery: ComposerDelivery = .standard, linkPreview: ComposerLinkPreview? = nil) {
        self.delivery = delivery
        self.linkPreview = linkPreview
    }
}

/// Saved content of the composer, with the reply or edit it belongs to. Attachments waiting
/// in the ``ComposerViewModel/attachmentQueue`` aren't part of it.
public struct ComposerDraft: Codable, Hashable, Sendable {
    /// Editor HTML for rich content, or `nil` for Markdown typed in plain-text mode.
    public var html: String?
    public var markdown: String
    /// Whether the draft is a new message, a reply or an edit.
    public var mode: ComposerMode
    /// For an edit: the message before it was changed.
    var originalMarkdown: String?
    /// For an edit: what was being written before it started.
    var setAside: SetAside?

    /// A draft interrupted by an edit, which is never an edit itself.
    struct SetAside: Codable, Hashable, Sendable {
        var html: String?
        var markdown: String
        var reply: ComposerReply?
    }

    public init(html: String?, markdown: String, mode: ComposerMode = .newMessage) {
        self.html = html
        self.markdown = markdown
        self.mode = mode
    }

    /// Reads drafts saved by earlier versions too, which had no mode.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        html = try container.decodeIfPresent(String.self, forKey: .html)
        markdown = try container.decode(String.self, forKey: .markdown)
        mode = try container.decodeIfPresent(ComposerMode.self, forKey: .mode) ?? .newMessage
        originalMarkdown = try container.decodeIfPresent(String.self, forKey: .originalMarkdown)
        setAside = try container.decodeIfPresent(SetAside.self, forKey: .setAside)
    }

    /// Whether there is nothing to save: no text, and no reply or edit.
    public var isEmpty: Bool { mode == .newMessage && markdown.isEmpty && (html?.isEmpty ?? true) }
}

/// What Return on the software keyboard does.
public enum ReturnKeyBehavior: Sendable {
    /// Start a new paragraph.
    case newline
    /// Send the message.
    case send
}
#endif
