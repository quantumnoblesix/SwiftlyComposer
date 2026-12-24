#if canImport(UIKit)
import UIKit

/// Draws mentions. A mention is always one attachment character, so the
/// renderer returns an attachment, typically a pill. In a heading, the font of
/// `style` is the heading's.
@MainActor
public protocol MentionRenderer {
    func attachment(for mention: Mention, style: ComposerStyle, traitCollection: UITraitCollection) -> NSTextAttachment
}

/// Draws mentions as rounded pills, or as styled text without a background.
public struct PillMentionRenderer: MentionRenderer {
    public enum Appearance: Sendable {
        /// The display text in a rounded capsule.
        case capsule
        /// Only the display text, optionally bold and prefixed (e.g. `"@"`).
        case text(bold: Bool = true, prefix: String = "")
    }

    public var appearance: Appearance
    public var horizontalPadding: CGFloat
    public var verticalPadding: CGFloat

    public init(appearance: Appearance = .capsule, horizontalPadding: CGFloat = 6, verticalPadding: CGFloat = 1) {
        self.appearance = appearance
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
    }

    public func attachment(for mention: Mention, style: ComposerStyle, traitCollection: UITraitCollection) -> NSTextAttachment {
        var font = style.font
        var displayText = mention.displayText
        var padding = CGSize(width: horizontalPadding, height: verticalPadding)
        var drawsBackground = true
        if case .text(let bold, let prefix) = appearance {
            if bold, let descriptor = font.fontDescriptor.withSymbolicTraits(.traitBold) {
                font = UIFont(descriptor: descriptor, size: font.pointSize)
            }
            if !displayText.hasPrefix(prefix) { displayText = prefix + displayText }
            padding = .zero
            drawsBackground = false
        }

        let text = NSAttributedString(string: displayText, attributes: [
            .font: font,
            .foregroundColor: style.mentionTextColor.resolvedColor(with: traitCollection),
        ])
        let textSize = text.size()
        let size = CGSize(
            width: ceil(textSize.width + padding.width * 2),
            height: ceil(font.lineHeight + padding.height * 2)
        )
        let format = UIGraphicsImageRendererFormat(for: traitCollection)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            if drawsBackground {
                style.mentionBackground.resolvedColor(with: traitCollection).setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2).fill()
            }
            text.draw(at: CGPoint(x: padding.width, y: padding.height + (font.lineHeight - textSize.height) / 2))
        }
        image.accessibilityLabel = displayText

        let attachment = NSTextAttachment(image: image)
        attachment.bounds = CGRect(x: 0, y: font.descender - padding.height, width: size.width, height: size.height)
        return attachment
    }
}
#endif
