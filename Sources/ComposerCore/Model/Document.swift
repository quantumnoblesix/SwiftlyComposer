/// The content of the composer: a non-empty list of paragraphs.
public struct Document: Hashable, Sendable {
    /// The paragraphs. Never empty.
    public internal(set) var paragraphs: [Paragraph]

    public init(paragraphs: [Paragraph] = []) {
        self.paragraphs = paragraphs.isEmpty ? [Paragraph()] : paragraphs
    }

    /// Creates an unformatted document, one paragraph per line.
    public init(plainText: String) {
        let lines = plainText.normalizingLineEndings().split(separator: "\n", omittingEmptySubsequences: false)
        self.init(paragraphs: lines.map { Paragraph(inlines: Inline.make(from: String($0), style: .plain)) })
    }

    /// The length of ``renderedText`` in UTF-16 code units.
    public var length: Int {
        paragraphs.reduce(0) { $0 + $1.length } + paragraphs.count - 1
    }

    /// Whether the document has no text. It may still have block formatting.
    public var isEmpty: Bool { length == 0 }

    /// The text as the editor shows it: paragraphs joined by `"\n"`, with
    /// placeholder characters for line breaks, mentions and custom emoji. Offsets in
    /// ``TextRange`` index into this string.
    public var renderedText: String {
        paragraphs.map(\.renderedText).joined(separator: "\n")
    }

    /// The text without formatting, with mentions spelled out and custom emoji
    /// as their `:shortcode:`.
    public var plainText: String {
        paragraphs.map(\.plainText).joined(separator: "\n")
    }

    struct Location: Equatable {
        var paragraph: Int
        var offset: Int
    }

    /// The paragraph and the offset inside it for a document offset. An offset
    /// at the end of a paragraph belongs to that paragraph.
    func location(of offset: Int) -> Location {
        var start = 0
        for (index, paragraph) in paragraphs.enumerated() {
            if offset <= start + paragraph.length {
                return Location(paragraph: index, offset: Swift.max(0, offset - start))
            }
            start += paragraph.length + 1
        }
        let last = paragraphs.count - 1
        return Location(paragraph: last, offset: paragraphs[last].length)
    }

    /// The index of the paragraph that contains `offset`. An offset at the
    /// end of a paragraph belongs to that paragraph.
    public func paragraphIndex(containing offset: Int) -> Int {
        location(of: offset).paragraph
    }

    /// The document offset where the paragraph at `index` starts.
    public func startOffset(ofParagraph index: Int) -> Int {
        paragraphs[..<index].reduce(0) { $0 + $1.length + 1 }
    }
}

extension String {
    func normalizingLineEndings() -> String {
        // "\r\n" is a single Character in Swift.
        String(map { $0 == "\r\n" || $0 == "\r" ? "\n" : $0 })
    }
}
