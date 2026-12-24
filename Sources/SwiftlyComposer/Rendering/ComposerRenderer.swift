#if canImport(UIKit)
import UIKit

/// Turns a ``Document`` into the attributed string the text view shows.
///
/// The string's characters are exactly ``Document/renderedText``: list
/// markers and block decorations travel as a ``BlockDecoration`` attribute
/// and are drawn by ``ComposerLayoutFragment``, and each mention or custom
/// emoji is one attachment character.
@MainActor
struct ComposerRenderer {
    var style: ComposerStyle
    var mentionRenderer: any MentionRenderer
    var traitCollection: UITraitCollection
    /// Reuses attachments between renders, so unchanged mentions and emoji keep
    /// equal attributes and the text view isn't edited for them.
    var attachmentCache: MentionAttachmentCache?
    var customEmojiRenderer: any CustomEmojiRenderer
    /// Called when the image of an emoji has loaded, after the emoji was dropped from
    /// ``attachmentCache``. Render the document again to show the image.
    var onCustomEmojiChange: (@MainActor () -> Void)?

    init(
        style: ComposerStyle,
        mentionRenderer: any MentionRenderer,
        traitCollection: UITraitCollection,
        attachmentCache: MentionAttachmentCache? = nil,
        customEmojiRenderer: any CustomEmojiRenderer = ImageCustomEmojiRenderer(),
        onCustomEmojiChange: (@MainActor () -> Void)? = nil
    ) {
        self.style = style.compatible(with: traitCollection)
        self.mentionRenderer = mentionRenderer
        self.traitCollection = traitCollection
        self.attachmentCache = attachmentCache
        self.customEmojiRenderer = customEmojiRenderer
        self.onCustomEmojiChange = onCustomEmojiChange
    }

    /// The attachment for a mention or custom emoji. `nil` for other content.
    private func attachment(for inline: Inline, headingLevel: Int?) -> NSTextAttachment? {
        let key = MentionAttachmentCache.Key(inline: inline, headingLevel: headingLevel)
        if let cached = attachmentCache?.attachments[key] { return cached }
        let style = style.applied(toHeading: headingLevel)
        let attachment: NSTextAttachment
        switch inline {
        case .text, .lineBreak:
            return nil
        case .mention(let mention):
            attachment = mentionRenderer.attachment(for: mention, style: style, traitCollection: traitCollection)
        case .customEmoji(let emoji):
            attachment = customEmojiRenderer.attachment(
                for: emoji,
                style: style,
                traitCollection: traitCollection
            ) { [weak attachmentCache, onCustomEmojiChange] in
                attachmentCache?.removeAttachments(for: emoji)
                onCustomEmojiChange?()
            }
        }
        attachmentCache?.attachments[key] = attachment
        return attachment
    }

    func attributedString(for document: Document) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let directions = rightToLeftDirections(in: document)
        for (index, paragraph) in document.paragraphs.enumerated() {
            let paragraphAttributes = self.paragraphAttributes(in: document, at: index, isRightToLeft: directions[index])
            let headingLevel = paragraph.headingLevel
            for inline in paragraph.inlines {
                switch inline {
                case .text(let string, let textStyle):
                    let attributes = textAttributes(for: textStyle, inCodeBlock: paragraph.isCodeBlock, headingLevel: headingLevel)
                        .merging(paragraphAttributes) { _, new in new }
                    result.append(NSAttributedString(string: string, attributes: attributes))
                case .lineBreak:
                    let attributes = textAttributes(for: .plain, inCodeBlock: paragraph.isCodeBlock, headingLevel: headingLevel)
                        .merging(paragraphAttributes) { _, new in new }
                    result.append(NSAttributedString(string: String(Inline.lineBreakCharacter), attributes: attributes))
                case .mention, .customEmoji:
                    guard let attachment = attachment(for: inline, headingLevel: headingLevel) else { continue }
                    let string = NSMutableAttributedString(attachment: attachment)
                    var textStyle = TextStyle.plain
                    textStyle.spoiler = inline.spoiler
                    let attributes = textAttributes(for: textStyle, inCodeBlock: false, headingLevel: headingLevel)
                        .merging(paragraphAttributes) { _, new in new }
                    string.addAttributes(attributes, range: NSRange(location: 0, length: string.length))
                    result.append(string)
                }
            }
            if index < document.paragraphs.count - 1 {
                let attributes = textAttributes(for: .plain, inCodeBlock: paragraph.isCodeBlock, headingLevel: headingLevel)
                    .merging(paragraphAttributes) { _, new in new }
                result.append(NSAttributedString(string: "\n", attributes: attributes))
            }
        }
        return result
    }

    /// The attributes for text typed at the model's cursor.
    func typingAttributes(for model: ComposerModel) -> [NSAttributedString.Key: Any] {
        let index = model.document.paragraphIndex(containing: model.selection.start)
        let paragraph = model.document.paragraphs[index]
        var style = model.typingStyle
        style.link = nil
        return textAttributes(for: style, inCodeBlock: paragraph.isCodeBlock, headingLevel: paragraph.headingLevel)
            .merging(paragraphAttributes(in: model.document, at: index)) { _, new in new }
    }

    /// The decoration of the document's last paragraph when it is empty, which
    /// TextKit cannot attach to any character.
    func trailingDecoration(for document: Document) -> BlockDecoration? {
        guard let last = document.paragraphs.last, last.isEmpty else { return nil }
        let decoration = paragraphAttributes(in: document, at: document.paragraphs.count - 1)[.blockDecoration] as? BlockDecoration
        return decoration?.isEmpty == false ? decoration : nil
    }

    // MARK: - Inline attributes

    func textAttributes(for textStyle: TextStyle, inCodeBlock: Bool, headingLevel: Int? = nil) -> [NSAttributedString.Key: Any] {
        let style = style.applied(toHeading: headingLevel)
        let formats = textStyle.formats
        let isCode = inCodeBlock || formats.contains(.inlineCode)
        var font = isCode ? style.codeFont : style.font
        var traits = font.fontDescriptor.symbolicTraits
        if formats.contains(.bold) { traits.insert(.traitBold) }
        if formats.contains(.italic) { traits.insert(.traitItalic) }
        if let descriptor = font.fontDescriptor.withSymbolicTraits(traits) {
            font = UIFont(descriptor: descriptor, size: font.pointSize)
        }

        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: style.textColor,
        ]
        if formats.contains(.underline) {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        if formats.contains(.strikethrough) {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if formats.contains(.inlineCode), !inCodeBlock {
            attributes[.backgroundColor] = style.inlineCodeBackground
        }
        if formats.contains(.spoiler) {
            attributes[.backgroundColor] = style.spoilerBackground
            attributes[.composerSpoiler] = textStyle.spoilerReason ?? ""
        }
        if let link = textStyle.link {
            attributes[.link] = URL(string: link) ?? link
            attributes[.foregroundColor] = style.linkColor
        }
        return attributes
    }

    // MARK: - Paragraph attributes

    func paragraphAttributes(in document: Document, at index: Int, isRightToLeft: Bool? = nil) -> [NSAttributedString.Key: Any] {
        let isRightToLeft = isRightToLeft ?? rightToLeftDirection(in: document, at: index)
        let paragraphs = document.paragraphs
        let paragraph = paragraphs[index]
        let containers = paragraph.containers

        var x: CGFloat = 0
        var trailingInset: CGFloat = 0
        var spacingBefore: CGFloat = 0
        var spacingAfter: CGFloat = 0
        var bars: [BlockDecoration.Bar] = []
        var backgrounds: [BlockDecoration.Background] = []

        for (depth, container) in containers.enumerated() {
            let prefix = containers[...depth]
            let isFirst = index == 0 || !paragraphs[index - 1].containers.starts(with: prefix)
            let isLast = index == paragraphs.count - 1 || !paragraphs[index + 1].containers.starts(with: prefix)

            func decorate(with block: BlockStyle) {
                switch block.decoration {
                case .sideBar(let width):
                    bars.append(.init(x: x, width: width, color: block.color.resolvedColor(with: traitCollection), continues: !isLast))
                    x += width + block.horizontalPadding
                case .background:
                    backgrounds.append(.init(
                        x: x,
                        color: block.color.resolvedColor(with: traitCollection),
                        cornerRadius: block.cornerRadius,
                        roundsTop: isFirst,
                        roundsBottom: isLast
                    ))
                    x += block.horizontalPadding
                    trailingInset += block.horizontalPadding
                    if isFirst { spacingBefore += block.verticalPadding }
                    if isLast { spacingAfter += block.verticalPadding }
                }
            }

            switch container {
            case .quote: decorate(with: style.quote)
            case .codeBlock: decorate(with: style.codeBlock)
            case .list: x += style.listIndent
            }
        }

        var marker: NSAttributedString?
        if let listStyle = paragraph.listStyle {
            let text: String
            switch listStyle {
            case .ordered:
                text = "\(listItemNumber(in: paragraphs, at: index))."
            case .unordered:
                // U+FE0E asks for the text (not emoji) presentation of the square.
                text = ["•", "◦", "▪\u{FE0E}"][(paragraph.listDepth - 1) % 3]
            }
            let markerStyle = NSMutableParagraphStyle()
            markerStyle.baseWritingDirection = isRightToLeft ? .rightToLeft : .leftToRight
            marker = NSAttributedString(string: text, attributes: [
                .font: style.applied(toHeading: paragraph.headingLevel).font.withMonospacedDigits(),
                .foregroundColor: style.listMarkerColor.resolvedColor(with: traitCollection),
                .paragraphStyle: markerStyle,
            ])
        }

        let paragraphStyle = NSMutableParagraphStyle()
        // Right-to-left paragraphs need an explicit direction for TextKit to lay
        // them out from the right. Left-to-right ones use `.natural` where that
        // means the same thing: iOS 27 stores an explicit left-to-right
        // direction as natural, and matching it avoids restyling on every keystroke.
        if isRightToLeft {
            paragraphStyle.baseWritingDirection = .rightToLeft
        } else {
            paragraphStyle.baseWritingDirection = traitCollection.layoutDirection == .rightToLeft ? .leftToRight : .natural
        }
        paragraphStyle.alignment = .natural
        paragraphStyle.firstLineHeadIndent = x
        paragraphStyle.headIndent = x
        paragraphStyle.tailIndent = -trailingInset
        paragraphStyle.paragraphSpacingBefore = spacingBefore
        paragraphStyle.paragraphSpacing = spacingAfter

        var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraphStyle]
        let decoration = BlockDecoration(
            marker: marker,
            markerTrailingX: x - 6,
            bars: bars,
            backgrounds: backgrounds,
            isRightToLeft: isRightToLeft
        )
        if !decoration.isEmpty {
            attributes[.blockDecoration] = decoration
        }
        return attributes
    }

    // MARK: - Writing direction

    /// Whether each paragraph is right-to-left. A paragraph takes the
    /// direction of its first strong letter; one without letters (such as a
    /// new, empty list item) continues the paragraph before it.
    func rightToLeftDirections(in document: Document) -> [Bool] {
        var directions: [Bool] = []
        var current = traitCollection.layoutDirection == .rightToLeft
        for paragraph in document.paragraphs {
            current = Self.isRightToLeft(paragraph) ?? current
            directions.append(current)
        }
        return directions
    }

    func rightToLeftDirection(in document: Document, at index: Int) -> Bool {
        for paragraph in document.paragraphs[...index].reversed() {
            if let direction = Self.isRightToLeft(paragraph) { return direction }
        }
        return traitCollection.layoutDirection == .rightToLeft
    }

    /// The direction of the paragraph's first strong letter, or `nil` if it has none.
    static func isRightToLeft(_ paragraph: Paragraph) -> Bool? {
        for case .text(let string, _) in paragraph.inlines {
            for scalar in string.unicodeScalars {
                if isRightToLeftScalar(scalar) { return true }
                if scalar.properties.isAlphabetic { return false }
            }
        }
        return nil
    }

    /// Hebrew, Arabic, Syriac, Thaana, N'Ko and other right-to-left scripts.
    private static func isRightToLeftScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF: true
        default: false
        }
    }

    /// The number shown for an ordered list item: the list's start plus the
    /// items before it in the same list.
    private func listItemNumber(in paragraphs: [Paragraph], at index: Int) -> Int {
        let containers = paragraphs[index].containers
        guard case .list(_, let start)? = containers.last else { return 1 }
        let depth = containers.count - 1
        let listPrefix = containers[...depth]
        var count = 0
        var previous = index - 1
        while previous >= 0, paragraphs[previous].containers.starts(with: listPrefix) {
            if paragraphs[previous].containers.count == depth + 1 { count += 1 }
            previous -= 1
        }
        return start + count
    }
}

extension NSAttributedString.Key {
    /// Marks a spoiler with its reason, or an empty string without one, so that it can be
    /// read back from the text view.
    static let composerSpoiler = NSAttributedString.Key("SwiftlyComposer.spoiler")
}

/// Attachments of mentions and custom emoji. Cleared when the style, a renderer or the traits change.
@MainActor
final class MentionAttachmentCache {
    struct Key: Hashable {
        /// A mention or a custom emoji.
        var inline: Inline
        /// Attachments are larger in a heading.
        var headingLevel: Int?
    }

    var attachments: [Key: NSTextAttachment] = [:]

    /// Drops every emoji with the same image, so that they are drawn again.
    func removeAttachments(for emoji: CustomEmoji) {
        attachments = attachments.filter { key, _ in
            guard case .customEmoji(let other) = key.inline else { return true }
            return other.url != emoji.url
        }
    }
}

extension UIFont {
    func withMonospacedDigits() -> UIFont {
        let descriptor = fontDescriptor.addingAttributes([
            .featureSettings: [[
                UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
                UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector,
            ]],
        ])
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}
#endif
