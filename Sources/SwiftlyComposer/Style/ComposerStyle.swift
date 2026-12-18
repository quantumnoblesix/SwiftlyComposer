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
    /// The font of the text. Until you set one, the composer uses the font
    /// the app sets with SwiftUI's `font(_:)` (iOS 26 and later), or the
    /// system body font.
    public var font: UIFont {
        get { storedFont }
        set {
            storedFont = newValue
            isFontCustomised = true
            if !isCodeFontCustomised { storedCodeFont = Self.codeFont(matching: newValue) }
        }
    }
    public var textColor: UIColor
    public var linkColor: UIColor
    public var placeholderColor: UIColor
    /// Font for inline code and code blocks; bold and italic are applied on top.
    /// Follows ``font`` in size until you set it.
    public var codeFont: UIFont {
        get { storedCodeFont }
        set {
            storedCodeFont = newValue
            isCodeFontCustomised = true
        }
    }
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

    private var storedFont: UIFont
    private var storedCodeFont: UIFont
    /// Whether ``font`` was chosen, rather than left to the app's font.
    public private(set) var isFontCustomised: Bool
    private var isCodeFontCustomised: Bool

    /// - Parameter font: The text's font; `nil` follows the app's SwiftUI font, or the system body font.
    public init(
        font: UIFont? = nil,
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
        let base = font ?? .preferredFont(forTextStyle: .body)
        self.storedFont = base
        self.isFontCustomised = font != nil
        self.storedCodeFont = codeFont ?? Self.codeFont(matching: base)
        self.isCodeFontCustomised = codeFont != nil
        self.textColor = textColor
        self.linkColor = linkColor
        self.placeholderColor = placeholderColor
        self.inlineCodeBackground = inlineCodeBackground
        self.codeBlock = codeBlock
        self.quote = quote
        self.listIndent = listIndent
        self.listMarkerColor = listMarkerColor
        self.mentionBackground = mentionBackground
        self.mentionTextColor = mentionTextColor
    }

    public static var standard: ComposerStyle { ComposerStyle() }

    /// The style with `environmentFont` in place of a font that wasn't chosen.
    func resolved(environmentFont: UIFont?) -> ComposerStyle {
        guard !isFontCustomised, let environmentFont else { return self }
        var style = self
        style.storedFont = environmentFont
        if !isCodeFontCustomised { style.storedCodeFont = Self.codeFont(matching: environmentFont) }
        return style
    }

    static func codeFont(matching font: UIFont) -> UIFont {
        .monospacedSystemFont(ofSize: font.pointSize * 0.94, weight: .regular)
    }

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
