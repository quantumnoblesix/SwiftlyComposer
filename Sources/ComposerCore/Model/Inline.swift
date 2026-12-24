/// A character-level format that can be toggled on text.
public enum InlineFormat: Int, CaseIterable, Hashable, Sendable, Comparable {
    case bold
    case italic
    case underline
    case strikethrough
    case inlineCode

    public static func < (lhs: InlineFormat, rhs: InlineFormat) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// The formatting of a run of text.
public struct TextStyle: Hashable, Sendable {
    public var formats: Set<InlineFormat>
    /// The link target, if the text is part of a link.
    public var link: String?

    public init(formats: Set<InlineFormat> = [], link: String? = nil) {
        self.formats = formats
        self.link = link
    }

    public static let plain = TextStyle()
}

/// An atomic reference to a user, a room, or everyone in the room.
public struct Mention: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case user
        case room
        case atRoom
    }

    public var kind: Kind
    /// The permalink of the mentioned entity. `nil` for ``Kind/atRoom``.
    public var url: String?
    /// The text shown for the mention, e.g. a display name.
    public var displayText: String

    public init(kind: Kind, url: String?, displayText: String) {
        self.kind = kind
        self.url = url
        self.displayText = displayText
    }
}

/// A piece of paragraph content.
public enum Inline: Hashable, Sendable {
    /// Styled text. Never contains `"\n"` or ``Inline/lineBreakCharacter``, and
    /// a ``Paragraph`` drops any ``Inline/attachmentCharacter`` in it.
    case text(String, TextStyle)
    /// A soft line break inside a paragraph (Shift-Enter, `<br>`).
    case lineBreak
    /// An atomic mention, rendered as a single attachment character.
    case mention(Mention)

    /// The character that stands for a ``lineBreak`` in rendered text.
    public static let lineBreakCharacter: Character = "\u{2028}"
    /// The character that stands for a ``Inline/mention(_:)`` in rendered text.
    public static let attachmentCharacter: Character = "\u{FFFC}"

    /// The length in UTF-16 code units of ``renderedText``.
    public var length: Int {
        switch self {
        case .text(let string, _): string.utf16.count
        case .lineBreak, .mention: 1
        }
    }

    /// The text as it appears in the editor.
    public var renderedText: String {
        switch self {
        case .text(let string, _): string
        case .lineBreak: String(Self.lineBreakCharacter)
        case .mention: String(Self.attachmentCharacter)
        }
    }

    /// The text without formatting, with mentions spelled out.
    public var plainText: String {
        switch self {
        case .text(let string, _): string
        case .lineBreak: "\n"
        case .mention(let mention): mention.displayText
        }
    }

    var style: TextStyle? {
        if case .text(_, let style) = self { style } else { nil }
    }

    /// Converts a string to inlines, turning ``lineBreakCharacter`` into ``lineBreak``.
    static func make(from string: String, style: TextStyle) -> [Inline] {
        var result: [Inline] = []
        for (index, part) in string.split(separator: lineBreakCharacter, omittingEmptySubsequences: false).enumerated() {
            if index > 0 { result.append(.lineBreak) }
            result.append(.text(String(part), style))
        }
        return result.normalized()
    }
}

extension Array where Element == Inline {
    var length: Int { reduce(0) { $0 + $1.length } }

    var renderedText: String { map(\.renderedText).joined() }

    var plainText: String { map(\.plainText).joined() }

    /// Removes stray ``Inline/attachmentCharacter``s from the text, so that only
    /// mentions produce one.
    func removingAttachmentCharacters() -> [Inline] {
        map { inline in
            switch inline {
            case .text(let string, let style):
                return .text(string.removingAttachmentCharacters(), style)
            case .lineBreak:
                return .lineBreak
            case .mention(var mention):
                mention.displayText = mention.displayText.removingAttachmentCharacters()
                return .mention(mention)
            }
        }
    }

    /// Merges neighbouring text runs with equal styles and drops empty ones.
    func normalized() -> [Inline] {
        var result: [Inline] = []
        result.reserveCapacity(count)
        for inline in self {
            if case .text(let string, let style) = inline {
                if string.isEmpty { continue }
                if case .text(let previous, let previousStyle)? = result.last, previousStyle == style {
                    result[result.count - 1] = .text(previous + string, style)
                    continue
                }
            }
            result.append(inline)
        }
        return result
    }

    /// Splits the content at a UTF-16 offset.
    func split(at offset: Int) -> (before: [Inline], after: [Inline]) {
        var before: [Inline] = []
        var after: [Inline] = []
        var position = 0
        for inline in self {
            let length = inline.length
            if position + length <= offset {
                before.append(inline)
            } else if position >= offset {
                after.append(inline)
            } else if case .text(let string, let style) = inline {
                let (head, tail) = string.split(atUTF16Offset: offset - position)
                before.append(.text(head, style))
                after.append(.text(tail, style))
            } else {
                after.append(inline)
            }
            position += length
        }
        return (before.normalized(), after.normalized())
    }

    func slice(from start: Int, to end: Int) -> [Inline] {
        split(at: end).before.split(at: start).after
    }

    func replacing(from start: Int, to end: Int, with replacement: [Inline]) -> [Inline] {
        let (head, rest) = split(at: start)
        let tail = rest.split(at: end - start).after
        return (head + replacement + tail).normalized()
    }

    /// Applies `transform` to the style of every text run between `start` and `end`.
    func mappingStyles(from start: Int, to end: Int, _ transform: (inout TextStyle) -> Void) -> [Inline] {
        let (head, rest) = split(at: start)
        let (middle, tail) = rest.split(at: end - start)
        let mapped = middle.map { inline -> Inline in
            guard case .text(let string, var style) = inline else { return inline }
            transform(&style)
            return .text(string, style)
        }
        return (head + mapped + tail).normalized()
    }

    /// The inline that covers the code unit at `index`, if any.
    func inline(atCodeUnit index: Int) -> Inline? {
        guard index >= 0 else { return nil }
        var position = 0
        for inline in self {
            position += inline.length
            if index < position { return inline }
        }
        return nil
    }
}

extension String {
    /// The string without ``Inline/attachmentCharacter``. Works on Unicode scalars,
    /// because a following combining character hides it from a `Character` comparison.
    func removingAttachmentCharacters() -> String {
        let attachments = Inline.attachmentCharacter.unicodeScalars
        guard unicodeScalars.contains(where: attachments.contains) else { return self }
        return String(String.UnicodeScalarView(unicodeScalars.filter { !attachments.contains($0) }))
    }

    /// Splits the string at a UTF-16 offset, moving back to a Unicode scalar
    /// boundary if the offset falls inside a surrogate pair.
    func split(atUTF16Offset offset: Int) -> (String, String) {
        let codeUnits = utf16
        let clamped = Swift.max(0, Swift.min(offset, codeUnits.count))
        var index = codeUnits.index(codeUnits.startIndex, offsetBy: clamped)
        while index > startIndex, index.samePosition(in: unicodeScalars) == nil {
            index = codeUnits.index(before: index)
        }
        return (String(self[..<index]), String(self[index...]))
    }
}
