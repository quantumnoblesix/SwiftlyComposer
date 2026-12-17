#if canImport(UIKit)
import UIKit

/// Draws mentions. A mention is always one attachment character, so the
/// renderer returns an attachment, typically a pill.
@MainActor
public protocol MentionRenderer {
    func attachment(for mention: Mention, style: ComposerStyle, traitCollection: UITraitCollection) -> NSTextAttachment
}

/// Draws mentions as rounded pills with the mention's display text.
public struct PillMentionRenderer: MentionRenderer {
    public var horizontalPadding: CGFloat
    public var verticalPadding: CGFloat

    public init(horizontalPadding: CGFloat = 6, verticalPadding: CGFloat = 1) {
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
    }

    public func attachment(for mention: Mention, style: ComposerStyle, traitCollection: UITraitCollection) -> NSTextAttachment {
        let text = NSAttributedString(string: mention.displayText, attributes: [
            .font: style.font,
            .foregroundColor: style.mentionTextColor.resolvedColor(with: traitCollection),
        ])
        let textSize = text.size()
        let size = CGSize(
            width: ceil(textSize.width + horizontalPadding * 2),
            height: ceil(style.font.lineHeight + verticalPadding * 2)
        )
        let format = UIGraphicsImageRendererFormat(for: traitCollection)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            style.mentionBackground.resolvedColor(with: traitCollection).setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2).fill()
            text.draw(at: CGPoint(x: horizontalPadding, y: verticalPadding + (style.font.lineHeight - textSize.height) / 2))
        }
        image.accessibilityLabel = mention.displayText

        let attachment = NSTextAttachment(image: image)
        attachment.bounds = CGRect(x: 0, y: style.font.descender - verticalPadding, width: size.width, height: size.height)
        return attachment
    }
}
#endif
