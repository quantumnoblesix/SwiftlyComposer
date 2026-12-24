#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers

/// A Genmoji, sticker or image that the keyboard, a paste or a drop inserted into the
/// composer. The text stays without it; send it as a sticker or an attachment.
public struct ComposerInsertedImage: Sendable {
    /// The image file.
    public var data: Data
    /// The format of ``data``.
    public var contentType: UTType
    /// What the image shows, e.g. the words a Genmoji was made from, if known.
    public var description: String?

    public init(data: Data, contentType: UTType, description: String? = nil) {
        self.data = data
        self.contentType = contentType
        self.description = description
    }

    init(_ glyph: NSAdaptiveImageGlyph) {
        self.init(
            data: glyph.imageContent,
            contentType: NSAdaptiveImageGlyph.contentType,
            description: glyph.contentDescription.isEmpty ? nil : glyph.contentDescription
        )
    }

    /// The image of an attachment, or `nil` if it holds none.
    @MainActor init?(_ attachment: NSTextAttachment) {
        let description = attachment.accessibilityLabel ?? attachment.image?.accessibilityLabel
        let file = attachment.fileWrapper.flatMap { $0.isRegularFile ? $0 : nil }
        let type = attachment.fileType.flatMap { UTType($0) }
            ?? file?.preferredFilename.flatMap { UTType(filenameExtension: ($0 as NSString).pathExtension) }
        if let data = attachment.contents ?? file?.regularFileContents, let type, type.conforms(to: .image) {
            self.init(data: data, contentType: type, description: description)
        } else if let data = attachment.image?.pngData() {
            self.init(data: data, contentType: .png, description: description)
        } else {
            return nil
        }
    }
}

/// Finds the images in attributed text. Each is drawn in place of one placeholder
/// character, which would be invisible in a message.
@MainActor
enum InsertedImages {
    static let placeholder: Unicode.Scalar = "\u{FFFC}"

    static func removingPlaceholders(from text: String) -> String {
        guard text.unicodeScalars.contains(placeholder) else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.filter { $0 != placeholder }))
    }

    /// The placeholders in `text` that aren't mentions, with the image each one stands for, if any.
    static func find(
        in text: NSAttributedString,
        isMention: (NSTextAttachment) -> Bool = { _ in false }
    ) -> [(range: NSRange, image: ComposerInsertedImage?)] {
        let string = text.string as NSString
        var result: [(range: NSRange, image: ComposerInsertedImage?)] = []
        var position = 0
        while position < string.length {
            let range = string.range(of: String(placeholder), options: .literal, range: NSRange(location: position, length: string.length - position))
            guard range.location != NSNotFound else { break }
            position = NSMaxRange(range)
            let attributes = text.attributes(at: range.location, effectiveRange: nil)
            if let glyph = attributes[.adaptiveImageGlyph] as? NSAdaptiveImageGlyph {
                result.append((range, ComposerInsertedImage(glyph)))
            } else if let attachment = attributes[.attachment] as? NSTextAttachment {
                if !isMention(attachment) { result.append((range, ComposerInsertedImage(attachment))) }
            } else {
                result.append((range, nil))
            }
        }
        return result
    }

    /// The text without its images, and the images.
    static func extract(from text: NSAttributedString) -> (text: NSAttributedString, images: [ComposerInsertedImage]) {
        let found = find(in: text)
        guard !found.isEmpty else { return (text, []) }
        let cleaned = NSMutableAttributedString(attributedString: text)
        for (range, _) in found.reversed() { cleaned.deleteCharacters(in: range) }
        return (cleaned, found.compactMap(\.image))
    }

    // MARK: - Item providers

    static func isImage(_ provider: NSItemProvider) -> Bool { imageType(of: provider) != nil }

    /// The most faithful image format. Types without a file extension can be an app's private format.
    private static func imageType(of provider: NSItemProvider) -> UTType? {
        let types = provider.registeredContentTypes.filter { $0.conforms(to: .image) }
        return types.first { $0.preferredFilenameExtension != nil } ?? types.first
    }

    /// Starts loading an image. The stream has one, or none if loading fails.
    static func startLoading(_ provider: NSItemProvider) -> AsyncStream<ComposerInsertedImage> {
        let (stream, continuation) = AsyncStream.makeStream(of: ComposerInsertedImage.self)
        guard let type = imageType(of: provider) else {
            continuation.finish()
            return stream
        }
        let name = provider.suggestedName
        _ = provider.loadDataRepresentation(for: type) { data, _ in
            if let data {
                continuation.yield(ComposerInsertedImage(data: data, contentType: type, description: name))
            }
            continuation.finish()
        }
        return stream
    }
}
#endif
