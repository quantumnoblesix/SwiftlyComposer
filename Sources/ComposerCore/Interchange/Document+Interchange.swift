extension Document {
    /// Creates a document from an HTML fragment, such as a Matrix
    /// `formatted_body` or the output of ``html``. Links that
    /// `mentionDetector` recognises become mentions.
    public init(html: String, mentionDetector: (any MentionDetector)? = nil) {
        self.init(paragraphs: HTMLImporter.paragraphs(from: html))
        if let mentionDetector { convertMentionLinks(using: mentionDetector) }
    }

    /// The content as HTML that ``init(html:mentionDetector:)`` reads back unchanged:
    /// one `<p>` per paragraph, mentions as `<a data-mention-type=…>`.
    /// Empty for an empty document.
    public var html: String {
        HTMLExporter.html(for: self, flavor: .editor)
    }

    /// The content as HTML to send in a message: top-level paragraphs joined
    /// with `<br />`, mentions as plain permalinks, `@room` as text.
    /// Empty for an empty document.
    public var messageHTML: String {
        HTMLExporter.html(for: self, flavor: .message)
    }
}

/// What to send for the composer's content.
public struct ComposerContent: Hashable, Sendable {
    /// Markdown for a message `body`.
    public var markdown: String
    /// HTML for a message `formatted_body`.
    public var html: String

    public init(markdown: String, html: String) {
        self.markdown = markdown
        self.html = html
    }
}

extension ComposerModel {
    /// Replaces the content with an HTML fragment and clears the undo history.
    @discardableResult
    public mutating func setContent(html: String) -> ComposerUpdate {
        setContent(Document(html: html, mentionDetector: mentionDetector))
    }

    /// The content as HTML that ``setContent(html:)`` reads back unchanged.
    public var html: String { document.html }
}

extension Document {
    /// Creates a document from Markdown. Each line becomes a paragraph; see
    /// ``markdown`` for the reverse. Links that `mentionDetector` recognises
    /// become mentions.
    public init(markdown: String, mentionDetector: (any MentionDetector)? = nil) {
        self.init(paragraphs: MarkdownImporter.paragraphs(from: markdown))
        if let mentionDetector { convertMentionLinks(using: mentionDetector) }
    }

    /// Replaces every whole link that `detector` recognises with a mention
    /// showing the link's text. If any of the text is a spoiler, the mention is one.
    mutating func convertMentionLinks(using detector: any MentionDetector) {
        for index in paragraphs.indices where !paragraphs[index].isCodeBlock {
            let inlines = paragraphs[index].inlines
            var converted: [Inline] = []
            var position = 0
            while position < inlines.count {
                guard let url = inlines[position].style?.link,
                      let kind = detector.mentionKind(forURL: url) else {
                    converted.append(inlines[position])
                    position += 1
                    continue
                }
                var text = ""
                var spoiler: Spoiler?
                while position < inlines.count, case .text(let string, let style) = inlines[position], style.link == url {
                    text += string
                    spoiler = spoiler ?? style.spoiler
                    position += 1
                }
                converted.append(.mention(Mention(kind: kind, url: url, displayText: text, spoiler: spoiler)))
            }
            paragraphs[index].inlines = converted.normalized()
        }
    }

    /// The content as Markdown that ``init(markdown:mentionDetector:)`` reads back, except for
    /// empty paragraphs, which Markdown cannot express. Spoilers are `||text||`; those with a
    /// reason, and custom emoji, are written as HTML.
    public var markdown: String {
        MarkdownExporter.markdown(for: self, flavor: .editor)
    }

    /// The content as Markdown to send as a message `body`: readable as plain
    /// text, with mentions written as their display text and custom emoji as their
    /// `:shortcode:`. Reasons of spoilers are left out.
    public var messageMarkdown: String {
        MarkdownExporter.markdown(for: self, flavor: .message)
    }
}

extension ComposerModel {
    /// Replaces the content with Markdown and clears the undo history.
    @discardableResult
    public mutating func setContent(markdown: String) -> ComposerUpdate {
        setContent(Document(markdown: markdown, mentionDetector: mentionDetector))
    }

    /// The content as Markdown that ``setContent(markdown:)`` reads back.
    public var markdown: String { document.markdown }

    /// The content to send: message Markdown for the `body` and message HTML
    /// for the `formatted_body`.
    public var content: ComposerContent {
        ComposerContent(markdown: document.messageMarkdown, html: document.messageHTML)
    }
}
