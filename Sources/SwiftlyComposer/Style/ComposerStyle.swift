#if canImport(UIKit)
import UIKit

/// How a quote or code block is drawn.
public struct BlockStyle {
    public enum Decoration {
        /// A filled background behind the block.
        case background
        /// A vertical bar on the leading side, `width` wide.
        case sideBar(width: CGFloat)
    }

    public var decoration: Decoration
    public var color: UIColor
    public var cornerRadius: CGFloat
    /// Space between the decoration and the text.
    public var horizontalPadding: CGFloat
    /// Space above and below the block's text (backgrounds only).
    public var verticalPadding: CGFloat

    public init(decoration: Decoration, color: UIColor, cornerRadius: CGFloat = 0, horizontalPadding: CGFloat = 8, verticalPadding: CGFloat = 0) {
        self.decoration = decoration
        self.color = color
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
    }
}

/// The look of the composer's text.
public struct ComposerStyle {
    public var font: UIFont
    public var textColor: UIColor
    public var linkColor: UIColor
    public var placeholderColor: UIColor
    /// Font for inline code and code blocks; bold and italic are applied on top.
    public var codeFont: UIFont
    public var inlineCodeBackground: UIColor
    /// Use an opaque colour for backgrounds: blocks are drawn line by line.
    public var codeBlock: BlockStyle
    public var quote: BlockStyle
    /// Indentation of each list level; markers are drawn in this space.
    public var listIndent: CGFloat
    public var listMarkerColor: UIColor
    /// Colours of the default mention pills.
    public var mentionBackground: UIColor
    public var mentionTextColor: UIColor

    public init(
        font: UIFont = .preferredFont(forTextStyle: .body),
        textColor: UIColor = .label,
        linkColor: UIColor = .link,
        placeholderColor: UIColor = .placeholderText,
        codeFont: UIFont? = nil,
        inlineCodeBackground: UIColor = .secondarySystemFill,
        codeBlock: BlockStyle = BlockStyle(decoration: .background, color: ComposerStyle.codeBlockBackground, cornerRadius: 6, horizontalPadding: 8, verticalPadding: 6),
        quote: BlockStyle = BlockStyle(decoration: .sideBar(width: 3), color: .systemGray3, horizontalPadding: 10),
        listIndent: CGFloat = 24,
        listMarkerColor: UIColor = .secondaryLabel,
        mentionBackground: UIColor = .systemBlue.withAlphaComponent(0.15),
        mentionTextColor: UIColor = .systemBlue
    ) {
        self.font = font
        self.textColor = textColor
        self.linkColor = linkColor
        self.placeholderColor = placeholderColor
        self.codeFont = codeFont ?? .monospacedSystemFont(ofSize: font.pointSize * 0.94, weight: .regular)
        self.inlineCodeBackground = inlineCodeBackground
        self.codeBlock = codeBlock
        self.quote = quote
        self.listIndent = listIndent
        self.listMarkerColor = listMarkerColor
        self.mentionBackground = mentionBackground
        self.mentionTextColor = mentionTextColor
    }

    public static var standard: ComposerStyle { ComposerStyle() }

    /// A custom font that scales with Dynamic Type like `textStyle`, falling
    /// back to the system font if `name` isn't available.
    public static func font(named name: String, size: CGFloat, relativeTo textStyle: UIFont.TextStyle = .body) -> UIFont {
        let base = UIFont(name: name, size: size) ?? .systemFont(ofSize: size)
        return UIFontMetrics(forTextStyle: textStyle).scaledFont(for: base)
    }

    /// An opaque fill: code-block lines are drawn one by one, and a
    /// translucent colour would darken where they meet.
    public static let codeBlockBackground = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.16, alpha: 1) : UIColor(white: 0.94, alpha: 1)
    }
}
#endif
