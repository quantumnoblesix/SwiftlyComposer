extension Document {
    /// Creates a document from an HTML fragment, such as a Matrix
    /// `formatted_body` or the output of ``html``.
    public init(html: String) {
        self.init(paragraphs: HTMLImporter.paragraphs(from: html))
    }

    /// The content as HTML that ``init(html:)`` reads back unchanged:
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
        setContent(Document(html: html))
    }

    /// The content as HTML that ``setContent(html:)`` reads back unchanged.
    public var html: String { document.html }
}

extension Document {
    /// Creates a document from Markdown. Each line becomes a paragraph; see
    /// ``markdown`` for the reverse.
    public init(markdown: String) {
        self.init(paragraphs: MarkdownImporter.paragraphs(from: markdown))
    }

    /// The content as Markdown that ``init(markdown:)`` reads back, except for
    /// empty paragraphs, which Markdown cannot express.
    public var markdown: String {
        MarkdownExporter.markdown(for: self, flavor: .editor)
    }

    /// The content as Markdown to send as a message `body`: readable as plain
    /// text, with mentions written as their display text.
    public var messageMarkdown: String {
        MarkdownExporter.markdown(for: self, flavor: .message)
    }
}

extension ComposerModel {
    /// Replaces the content with Markdown and clears the undo history.
    @discardableResult
    public mutating func setContent(markdown: String) -> ComposerUpdate {
        setContent(Document(markdown: markdown))
    }

    /// The content as Markdown that ``setContent(markdown:)`` reads back.
    public var markdown: String { document.markdown }

    /// The content to send: message Markdown for the `body` and message HTML
    /// for the `formatted_body`.
    public var content: ComposerContent {
        ComposerContent(markdown: document.messageMarkdown, html: document.messageHTML)
    }
}
