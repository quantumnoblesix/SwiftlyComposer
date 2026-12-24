#if canImport(UIKit)
import UIKit

/// Draws custom emoji. An emoji is always one attachment character, so the
/// renderer returns an attachment, typically with the emoji's image. In a
/// heading, the font of `style` is the heading's.
@MainActor
public protocol CustomEmojiRenderer {
    /// The attachment to show for `emoji` now.
    ///
    /// If the image isn't there yet, return a placeholder, load the image and
    /// then call `refresh`: the composer asks for the attachment again. Call it
    /// only after this method has returned. The attachment is kept until then,
    /// or until the style, the renderer or the traits change.
    func attachment(
        for emoji: CustomEmoji,
        style: ComposerStyle,
        traitCollection: UITraitCollection,
        refresh: @escaping @MainActor () -> Void
    ) -> NSTextAttachment
}

/// Draws custom emoji as images as tall as a line of text, and as their
/// `:shortcode:` while there is no image.
///
/// ```swift
/// ImageCustomEmojiRenderer { emoji, refresh in
///     if let image = cache.image(for: emoji.url) { return image }
///     Task {
///         if await cache.load(emoji.url) { refresh() }
///     }
///     return nil
/// }
/// ```
public struct ImageCustomEmojiRenderer: CustomEmojiRenderer {
    /// Returns the image of an emoji if it is loaded. Otherwise it returns `nil`,
    /// starts loading and calls `refresh` when the image is there; don't call it when
    /// loading fails. It can be asked for the same emoji again while it loads.
    public typealias ImageProvider = @MainActor (_ emoji: CustomEmoji, _ refresh: @escaping @MainActor () -> Void) -> UIImage?

    /// The widest an emoji may be, as a multiple of its height. Wider images are scaled down.
    public var maximumAspectRatio: CGFloat
    private let image: ImageProvider

    /// Without `image`, every emoji is drawn as its shortcode.
    public init(maximumAspectRatio: CGFloat = 4, image: @escaping ImageProvider = { _, _ in nil }) {
        self.maximumAspectRatio = maximumAspectRatio
        self.image = image
    }

    public func attachment(
        for emoji: CustomEmoji,
        style: ComposerStyle,
        traitCollection: UITraitCollection,
        refresh: @escaping @MainActor () -> Void
    ) -> NSTextAttachment {
        let height = ceil(style.font.lineHeight)
        let drawn: UIImage
        let size: CGSize
        if let image = image(emoji, refresh), image.size.width > 0, image.size.height > 0 {
            let scale = min(height / image.size.height, height * maximumAspectRatio / image.size.width)
            size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            // A copy, so that the label below doesn't change the app's image.
            drawn = image.withRenderingMode(.alwaysOriginal)
        } else {
            let text = NSAttributedString(string: emoji.plainText, attributes: [
                .font: style.font,
                .foregroundColor: style.textColor.resolvedColor(with: traitCollection),
            ])
            size = CGSize(width: ceil(text.size().width), height: height)
            let format = UIGraphicsImageRendererFormat(for: traitCollection)
            drawn = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                // On the baseline of the text around it: the height is rounded up.
                text.draw(at: CGPoint(x: 0, y: height - style.font.lineHeight))
            }
        }
        drawn.accessibilityLabel = emoji.title ?? emoji.shortcode

        // Not `init(image:)`, whose attachments report empty bounds on iOS 27.
        let attachment = NSTextAttachment()
        attachment.image = drawn
        // Centred on the line, for images scaled down to the maximum width.
        attachment.bounds = CGRect(x: 0, y: style.font.descender + (height - size.height) / 2, width: size.width, height: size.height)
        return attachment
    }
}
#endif
