/// The kind of a list.
public enum ListStyle: Hashable, Sendable {
    case ordered
    case unordered
}

/// A block that encloses a paragraph.
public enum BlockContainer: Hashable, Sendable {
    case quote
    /// A list item of a list with the given style. `start` is the number of
    /// the first item of an ordered list.
    case list(ListStyle, start: Int = 1)
    /// A code block. Always the innermost container of a paragraph.
    case codeBlock

    var listStyle: ListStyle? {
        if case .list(let style, _) = self { style } else { nil }
    }
}

/// One line of the document, with the blocks that enclose it.
///
/// The document is a flat list of paragraphs. Block structure is described by
/// each paragraph's ``containers``, ordered from outermost to innermost:
/// `[.quote, .list(.unordered)]` is a bullet item inside a quote, and
/// `[.list(.ordered), .list(.unordered)]` is a bullet item nested in a
/// numbered item. Consecutive paragraphs with matching containers belong to
/// the same block, so each paragraph of a code block is one line of code and
/// each list paragraph is one list item.
public struct Paragraph: Hashable, Sendable {
    public var containers: [BlockContainer]
    public internal(set) var inlines: [Inline]

    public init(containers: [BlockContainer] = [], inlines: [Inline] = []) {
        self.containers = containers
        self.inlines = inlines.normalized()
    }

    /// The length in UTF-16 code units.
    public var length: Int { inlines.length }

    public var isEmpty: Bool { inlines.isEmpty }

    /// Whether the paragraph is a line of a code block.
    public var isCodeBlock: Bool { containers.last == .codeBlock }

    /// The list style, if the paragraph is a list item (its innermost container is a list).
    public var listStyle: ListStyle? { containers.last?.listStyle }

    /// How many lists enclose the paragraph.
    public var listDepth: Int { containers.count { $0.listStyle != nil } }

    public var renderedText: String { inlines.renderedText }

    public var plainText: String { inlines.plainText }

    /// The UTF-16 length of the character (grapheme cluster) that ends at `offset`.
    func characterLength(endingAt offset: Int) -> Int {
        let text = renderedText
        let index = text.utf16.index(text.utf16.startIndex, offsetBy: offset)
        return text[..<index].last?.utf16.count ?? 0
    }

    /// The UTF-16 length of the character (grapheme cluster) that starts at `offset`.
    func characterLength(startingAt offset: Int) -> Int {
        let text = renderedText
        let index = text.utf16.index(text.utf16.startIndex, offsetBy: offset)
        return text[index...].first?.utf16.count ?? 0
    }

    // MARK: Code blocks

    /// Whether the paragraph holds only what a code line may hold: plain text.
    var isValidCodeLine: Bool {
        inlines.allSatisfy { $0.style == .plain }
    }

    /// Converts the paragraph into code lines: formatting and links are
    /// dropped, mentions become their display text, and line breaks start new lines.
    func convertedToCodeLines() -> [Paragraph] {
        let codeContainers = containers.filter { $0.listStyle == nil && $0 != .codeBlock } + [.codeBlock]
        var lines: [String] = [""]
        for inline in inlines {
            switch inline {
            case .text(let string, _): lines[lines.count - 1] += string
            case .mention(let mention): lines[lines.count - 1] += mention.displayText
            case .lineBreak: lines.append("")
            }
        }
        return lines.map { Paragraph(containers: codeContainers, inlines: [.text($0, .plain)]) }
    }

    /// Maps an offset in this paragraph to the matching offset in the joined
    /// text of ``convertedToCodeLines()``.
    func codeLineOffset(for offset: Int) -> Int {
        var position = 0
        var converted = 0
        for inline in inlines {
            let length = inline.length
            if offset >= position + length {
                position += length
                if case .mention(let mention) = inline {
                    converted += mention.displayText.utf16.count
                } else {
                    converted += length
                }
            } else {
                converted += offset - position
                break
            }
        }
        return converted
    }
}
