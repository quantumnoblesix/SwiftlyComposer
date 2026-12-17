#if canImport(UIKit)
import UIKit

/// Turns a ``Document`` into the attributed string the text view shows.
///
/// The string's characters are exactly ``Document/renderedText``: list
/// markers and block decorations travel as a ``BlockDecoration`` attribute
/// and are drawn by ``ComposerLayoutFragment``, and each mention is one
/// attachment character.
@MainActor
struct ComposerRenderer {
    var style: ComposerStyle
    var mentionRenderer: any MentionRenderer
    var traitCollection: UITraitCollection
    /// Reuses pill attachments between renders, so unchanged mentions keep
    /// equal attributes and the text view isn't edited for them.
    var attachmentCache: MentionAttachmentCache?

    private func attachment(for mention: Mention) -> NSTextAttachment {
        if let cached = attachmentCache?.attachments[mention] { return cached }
        let attachment = mentionRenderer.attachment(for: mention, style: style, traitCollection: traitCollection)
        attachmentCache?.attachments[mention] = attachment
        return attachment
    }

    func attributedString(for document: Document) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for (index, paragraph) in document.paragraphs.enumerated() {
            let paragraphAttributes = self.paragraphAttributes(in: document, at: index)
            for inline in paragraph.inlines {
                switch inline {
                case .text(let string, let textStyle):
                    let attributes = textAttributes(for: textStyle, inCodeBlock: paragraph.isCodeBlock)
                        .merging(paragraphAttributes) { _, new in new }
                    result.append(NSAttributedString(string: string, attributes: attributes))
                case .lineBreak:
                    let attributes = textAttributes(for: .plain, inCodeBlock: paragraph.isCodeBlock)
                        .merging(paragraphAttributes) { _, new in new }
                    result.append(NSAttributedString(string: String(Inline.lineBreakCharacter), attributes: attributes))
                case .mention(let mention):
                    let attachment = attachment(for: mention)
                    let string = NSMutableAttributedString(attachment: attachment)
                    let attributes = textAttributes(for: .plain, inCodeBlock: false).merging(paragraphAttributes) { _, new in new }
                    string.addAttributes(attributes, range: NSRange(location: 0, length: string.length))
                    result.append(string)
                }
            }
            if index < document.paragraphs.count - 1 {
                let attributes = textAttributes(for: .plain, inCodeBlock: paragraph.isCodeBlock)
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
        return textAttributes(for: style, inCodeBlock: paragraph.isCodeBlock)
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

    func textAttributes(for textStyle: TextStyle, inCodeBlock: Bool) -> [NSAttributedString.Key: Any] {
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
        if let link = textStyle.link {
            attributes[.link] = URL(string: link) ?? link
            attributes[.foregroundColor] = style.linkColor
        }
        return attributes
    }

    // MARK: - Paragraph attributes

    func paragraphAttributes(in document: Document, at index: Int) -> [NSAttributedString.Key: Any] {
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
            marker = NSAttributedString(string: text, attributes: [
                .font: style.font.withMonospacedDigits(),
                .foregroundColor: style.listMarkerColor.resolvedColor(with: traitCollection),
            ])
        }

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.firstLineHeadIndent = x
        paragraphStyle.headIndent = x
        paragraphStyle.tailIndent = -trailingInset
        paragraphStyle.paragraphSpacingBefore = spacingBefore
        paragraphStyle.paragraphSpacing = spacingAfter

        var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraphStyle]
        let decoration = BlockDecoration(marker: marker, markerTrailingX: x - 6, bars: bars, backgrounds: backgrounds)
        if !decoration.isEmpty {
            attributes[.blockDecoration] = decoration
        }
        return attributes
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

/// Pill attachments by mention. Cleared when the style, renderer or traits change.
@MainActor
final class MentionAttachmentCache {
    var attachments: [Mention: NSTextAttachment] = [:]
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
