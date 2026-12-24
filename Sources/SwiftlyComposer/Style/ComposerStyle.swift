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
    /// Marks spoilers, which stay readable while they are written.
    public var spoilerBackground: UIColor
    /// The size of headings of level 1 to 6 as multiples of ``font``'s size. Levels
    /// beyond the end of the list take its last value.
    public var headingScales: [CGFloat]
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

    /// Leave `font` `nil` to follow the app's SwiftUI font, or the system body font.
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
        mentionTextColor: UIColor = .systemBlue,
        spoilerBackground: UIColor = .systemPurple.withAlphaComponent(0.2),
        headingScales: [CGFloat] = ComposerStyle.defaultHeadingScales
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
        self.spoilerBackground = spoilerBackground
        self.headingScales = headingScales
    }

    public static let defaultHeadingScales: [CGFloat] = [1.6, 1.4, 1.25, 1.15, 1.05, 1]

    /// The font of headings of `level`: ``font`` in bold, scaled by ``headingScales``.
    public func headingFont(level: Int) -> UIFont {
        headingFont(from: font, level: level)
    }

    private func headingFont(from font: UIFont, level: Int) -> UIFont {
        let scale = level <= headingScales.count ? headingScales[max(level, 1) - 1] : headingScales.last ?? 1
        let traits = font.fontDescriptor.symbolicTraits.union(.traitBold)
        return UIFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits) ?? font.fontDescriptor, size: font.pointSize * scale)
    }

    /// The style of the text in a paragraph: the same with heading fonts in a heading.
    func applied(toHeading level: Int?) -> ComposerStyle {
        guard let level else { return self }
        var style = self
        style.storedFont = headingFont(from: storedFont, level: level)
        style.storedCodeFont = headingFont(from: storedCodeFont, level: level)
        return style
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

    /// The style with a system text style font, such as the default body font, in its size
    /// for the Dynamic Type setting of `traitCollection`. The font keeps the size of the
    /// setting it was created with otherwise. Fonts of another size are left alone.
    func compatible(with traitCollection: UITraitCollection) -> ComposerStyle {
        guard let name = storedFont.fontDescriptor.object(forKey: .textStyle) as? String else { return self }
        let textStyle = UIFont.TextStyle(rawValue: name)
        let size = UIFont.preferredFont(forTextStyle: textStyle, compatibleWith: traitCollection).pointSize
        guard size != storedFont.pointSize, Self.contentSizeCategories.contains(where: {
            let traits = UITraitCollection(preferredContentSizeCategory: $0)
            return UIFont.preferredFont(forTextStyle: textStyle, compatibleWith: traits).pointSize == storedFont.pointSize
        }) else { return self }
        var style = self
        style.storedFont = UIFont(descriptor: storedFont.fontDescriptor, size: size)
        if !isCodeFontCustomised { style.storedCodeFont = Self.codeFont(matching: style.storedFont) }
        return style
    }

    private static let contentSizeCategories: [UIContentSizeCategory] = [
        .extraSmall, .small, .medium, .large, .extraLarge, .extraExtraLarge, .extraExtraExtraLarge,
        .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
        .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge,
    ]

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
