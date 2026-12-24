#if canImport(UIKit)
import Foundation
import LinkPresentation
import UIKit
import UniformTypeIdentifiers

/// Loads link previews with the system's Link Presentation framework, straight from the
/// site to the device.
///
/// - Important: The site, and any other server its page loads pictures from, sees the
///   user's IP address and the link while the message is still being written. Choose this
///   provider only if that suits your app, and consider asking the user first. See
///   ``ComposerLinkPreviewProvider`` for alternatives.
///
/// Link Presentation doesn't offer a page's description, so
/// ``ComposerLinkPreview/summary`` is always `nil`.
public struct SystemLinkPreviewProvider: ComposerLinkPreviewProvider {
    private let loadsImage: Bool
    private let timeout: TimeInterval

    /// The longest side of a preview's image, in pixels.
    static let maximumImageSize = 600

    /// - Parameters:
    ///   - loadsImage: Whether to load the page's picture too, which can contact more servers.
    ///   - timeout: How many seconds a page may take.
    public init(loadsImage: Bool = true, timeout: TimeInterval = 10) {
        self.loadsImage = loadsImage
        self.timeout = timeout
    }

    // Link Presentation loads pages in a web view, which belongs on the main thread.
    @MainActor
    public func preview(for url: URL) async throws -> ComposerLinkPreview? {
        try Task.checkCancellation()
        // Used on the main actor only.
        nonisolated(unsafe) let provider = LPMetadataProvider()
        provider.shouldFetchSubresources = loadsImage
        provider.timeout = timeout
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                provider.startFetchingMetadata(for: url) { @Sendable [loadsImage] metadata, error in
                    guard let metadata else {
                        continuation.resume(throwing: error ?? URLError(.badServerResponse))
                        return
                    }
                    let preview = ComposerLinkPreview(
                        url: url,
                        title: metadata.title?.trimmingCharacters(in: .whitespacesAndNewlines),
                        // Where the link really leads, which can be another site.
                        siteName: metadata.url.map(ComposerLinkPreview.site)
                    )
                    guard loadsImage, let image = metadata.imageProvider ?? metadata.iconProvider else {
                        continuation.resume(returning: preview)
                        return
                    }
                    _ = image.loadDataRepresentation(for: .image) { data, _ in
                        var preview = preview
                        preview.image = data.flatMap(Self.reduced).map { .data($0) }
                        continuation.resume(returning: preview)
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in provider.cancel() }
        }
    }

    /// A smaller copy of an image, small enough to send, without its metadata.
    static func reduced(_ data: Data) -> Data? {
        guard let image = ComposerLinkPreview.thumbnail(of: .data(data), maximumSize: maximumImageSize) else { return nil }
        let isOpaque = [CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(image.cgImage?.alphaInfo ?? .last)
        return isOpaque ? image.jpegData(compressionQuality: 0.8) : image.pngData()
    }
}

extension ComposerLinkPreview {
    /// Decodes an image no larger than needed, whatever the size of the original.
    static func thumbnail(of image: ImageSource, maximumSize: Int) -> UIImage? {
        let source = switch image {
        case .data(let data): CGImageSourceCreateWithData(data as CFData, nil)
        case .file(let url): CGImageSourceCreateWithURL(url as CFURL, nil)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumSize,
        ]
        guard let source, let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: thumbnail)
    }
}
#endif
