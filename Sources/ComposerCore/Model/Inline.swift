/// A character-level format that can be toggled on text.
public enum InlineFormat: Int, CaseIterable, Hashable, Sendable, Comparable {
    case bold
    case italic
    case underline
    case strikethrough
    case inlineCode
    /// Text hidden until the reader reveals it.
    case spoiler

    public static func < (lhs: InlineFormat, rhs: InlineFormat) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Marks content that is hidden until the reader reveals it.
public struct Spoiler: Hashable, Sendable {
    /// Why the content is hidden, shown in its place. `nil` if no reason is given.
    public let reason: String?

    /// Creates a spoiler. A blank `reason` counts as none, and line breaks in it become spaces.
    public init(reason: String? = nil) {
        let reason = reason?.singleLine() ?? ""
        self.reason = reason.isEmpty ? nil : reason
    }
}

/// The formatting of a run of text.
public struct TextStyle: Hashable, Sendable {
    public var formats: Set<InlineFormat> {
        didSet { if !formats.contains(.spoiler) { spoilerReason = nil } }
    }
    /// The link target, if the text is part of a link.
    public var link: String?
    /// The reason given for ``InlineFormat/spoiler``, if any. Set it with ``spoiler``.
    public private(set) var spoilerReason: String?

    /// `spoilerReason` is ignored unless `formats` contains ``InlineFormat/spoiler``.
    public init(formats: Set<InlineFormat> = [], link: String? = nil, spoilerReason: String? = nil) {
        self.formats = formats
        self.link = link
        self.spoilerReason = formats.contains(.spoiler) ? Spoiler(reason: spoilerReason).reason : nil
    }

    /// The spoiler the text is in: ``InlineFormat/spoiler`` together with its reason.
    public var spoiler: Spoiler? {
        get { formats.contains(.spoiler) ? Spoiler(reason: spoilerReason) : nil }
        set {
            if newValue != nil { formats.insert(.spoiler) } else { formats.remove(.spoiler) }
            spoilerReason = newValue?.reason
        }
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
    /// The spoiler the mention is in, if any.
    public var spoiler: Spoiler?

    public init(kind: Kind, url: String?, displayText: String, spoiler: Spoiler? = nil) {
        self.kind = kind
        self.url = url
        self.displayText = displayText
        self.spoiler = spoiler
    }
}

/// An atomic image that stands for a word, such as an emoji of a Matrix image pack.
public struct CustomEmoji: Hashable, Sendable {
    /// The name without the colons around it, e.g. `party` for `:party:`.
    public let shortcode: String
    /// The address of the image, usually an `mxc://` URI.
    public var url: String
    /// A description of the emoji, if it has one besides its shortcode.
    public var title: String?
    /// The spoiler the emoji is in, if any.
    public var spoiler: Spoiler?

    /// Creates an emoji. Colons around `shortcode` are dropped.
    public init(shortcode: String, url: String, title: String? = nil, spoiler: Spoiler? = nil) {
        let name = shortcode.singleLine().trimmingColons()
        self.shortcode = name.isEmpty ? "emoji" : name
        self.url = url
        self.title = title
        self.spoiler = spoiler
    }

    /// The emoji as plain text: `:shortcode:`.
    public var plainText: String { ":\(shortcode):" }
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
    /// An atomic image, rendered as a single attachment character.
    case customEmoji(CustomEmoji)

    /// The character that stands for a ``lineBreak`` in rendered text.
    public static let lineBreakCharacter: Character = "\u{2028}"
    /// The character that stands for a ``Inline/mention(_:)`` or a
    /// ``Inline/customEmoji(_:)`` in rendered text.
    public static let attachmentCharacter: Character = "\u{FFFC}"

    /// The length in UTF-16 code units of ``renderedText``.
    public var length: Int {
        switch self {
        case .text(let string, _): string.utf16.count
        case .lineBreak, .mention, .customEmoji: 1
        }
    }

    /// The text as it appears in the editor.
    public var renderedText: String {
        switch self {
        case .text(let string, _): string
        case .lineBreak: String(Self.lineBreakCharacter)
        case .mention, .customEmoji: String(Self.attachmentCharacter)
        }
    }

    /// The text without formatting, with mentions spelled out and custom emoji
    /// as their `:shortcode:`.
    public var plainText: String {
        switch self {
        case .text(let string, _): string
        case .lineBreak: "\n"
        case .mention(let mention): mention.displayText
        case .customEmoji(let emoji): emoji.plainText
        }
    }

    var style: TextStyle? {
        if case .text(_, let style) = self { style } else { nil }
    }

    /// Whether the content is one attachment character: a mention or a custom emoji.
    var isAtom: Bool {
        switch self {
        case .text, .lineBreak: false
        case .mention, .customEmoji: true
        }
    }

    /// The spoiler the content is in. The only format mentions and custom emoji
    /// have, because leaving them out of a spoiler would reveal them. Setting it
    /// on a line break does nothing.
    public internal(set) var spoiler: Spoiler? {
        get {
            switch self {
            case .text(_, let style): style.spoiler
            case .lineBreak: nil
            case .mention(let mention): mention.spoiler
            case .customEmoji(let emoji): emoji.spoiler
            }
        }
        set {
            switch self {
            case .text(let string, var style):
                style.spoiler = newValue
                self = .text(string, style)
            case .lineBreak:
                break
            case .mention(var mention):
                mention.spoiler = newValue
                self = .mention(mention)
            case .customEmoji(var emoji):
                emoji.spoiler = newValue
                self = .customEmoji(emoji)
            }
        }
    }

    /// The formats that text typed next to the content continues: all of a text's, and
    /// only the spoiler of a mention or custom emoji.
    var continuedStyle: TextStyle? {
        if let style { return TextStyle(formats: style.formats, spoilerReason: style.spoilerReason) }
        return spoiler.map { TextStyle(formats: [.spoiler], spoilerReason: $0.reason) }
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
    /// mentions and custom emoji produce one.
    func removingAttachmentCharacters() -> [Inline] {
        map { inline in
            switch inline {
            case .text(let string, let style):
                return .text(string.removingAttachmentCharacters(), style)
            case .lineBreak, .customEmoji:
                return inline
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
    /// Mentions and custom emoji take only the spoiler from the transformed style.
    func mappingStyles(from start: Int, to end: Int, _ transform: (inout TextStyle) -> Void) -> [Inline] {
        let (head, rest) = split(at: start)
        let (middle, tail) = rest.split(at: end - start)
        let mapped = middle.map { inline -> Inline in
            var inline = inline
            if case .text(let string, var style) = inline {
                transform(&style)
                return .text(string, style)
            }
            var style = inline.continuedStyle ?? .plain
            transform(&style)
            inline.spoiler = style.spoiler
            return inline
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
    /// The string on one line, without attachment characters and surrounding whitespace.
    func singleLine() -> String {
        String(removingAttachmentCharacters().map { $0.isNewline ? " " : $0 }).trimmingWhitespace()
    }

    fileprivate func trimmingColons() -> String {
        String(drop { $0 == ":" }.reversed().drop { $0 == ":" }.reversed())
    }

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
