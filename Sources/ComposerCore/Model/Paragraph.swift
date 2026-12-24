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
    /// A code block. Always the innermost container of a paragraph. `language`
    /// is the name given to the code's language, such as `swift`, if any.
    case codeBlock(language: String? = nil)

    var listStyle: ListStyle? {
        if case .list(let style, _) = self { style } else { nil }
    }

    var isCodeBlock: Bool {
        if case .codeBlock = self { true } else { false }
    }

    /// `name` if HTML and Markdown can both carry it as the language of a code
    /// block. `nil` if it is empty or contains whitespace, backticks, control
    /// characters or an ``Inline/attachmentCharacter``.
    static func usableCodeLanguage(_ name: some StringProtocol) -> String? {
        let isUsable = !name.isEmpty && name.unicodeScalars.allSatisfy { scalar in
            !scalar.properties.isWhitespace
                && scalar.properties.generalCategory != .control
                && scalar != "`" && scalar != "\u{FFFC}"
        }
        return isUsable ? String(name) : nil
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
///
/// A paragraph can also be a heading, inside a quote or a list item too. Every
/// heading is a block of its own, so its level is a property of the paragraph.
public struct Paragraph: Hashable, Sendable {
    public var containers: [BlockContainer] {
        didSet { if isCodeBlock { headingLevel = nil } }
    }
    /// The level of a heading, from 1 to 6, or `nil` for a normal paragraph. Other
    /// values are moved into that range, and a line of a code block stays `nil`.
    public var headingLevel: Int? {
        didSet { headingLevel = Self.usableHeadingLevel(headingLevel, in: containers) }
    }
    public internal(set) var inlines: [Inline]

    public init(containers: [BlockContainer] = [], headingLevel: Int? = nil, inlines: [Inline] = []) {
        self.containers = containers
        self.headingLevel = Self.usableHeadingLevel(headingLevel, in: containers)
        self.inlines = inlines.removingAttachmentCharacters().normalized()
    }

    private static func usableHeadingLevel(_ level: Int?, in containers: [BlockContainer]) -> Int? {
        containers.last?.isCodeBlock == true ? nil : level.map { min(max($0, 1), 6) }
    }

    /// The length in UTF-16 code units.
    public var length: Int { inlines.length }

    public var isEmpty: Bool { inlines.isEmpty }

    /// Whether the paragraph is a line of a code block.
    public var isCodeBlock: Bool { containers.last?.isCodeBlock == true }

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
    /// dropped, mentions and custom emoji become text, and line breaks start new lines.
    /// The lines belong to `codeBlock`, or else to the code block the paragraph is
    /// already in, or else to one without a language.
    func convertedToCodeLines(in codeBlock: BlockContainer? = nil) -> [Paragraph] {
        let codeBlock = codeBlock ?? containers.last { $0.isCodeBlock } ?? .codeBlock()
        let codeContainers = containers.filter { $0.listStyle == nil && !$0.isCodeBlock } + [codeBlock]
        var lines: [String] = [""]
        for inline in inlines {
            switch inline {
            case .text(let string, _): lines[lines.count - 1] += string
            case .mention, .customEmoji: lines[lines.count - 1] += inline.plainText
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
                converted += inline.plainText.utf16.count
            } else {
                converted += offset - position
                break
            }
        }
        return converted
    }
}
