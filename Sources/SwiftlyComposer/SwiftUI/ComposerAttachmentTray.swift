#if canImport(UIKit)
import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// A row of the files waiting in a ``ComposerAttachmentQueue``: thumbnails of images and
/// videos, and cards for other files. Each can be removed, and retried if it failed.
///
/// ```swift
/// ComposerAttachmentTray(queue: queue, theme: composer.theme) { item in
///     preview = item.attachment
/// }
/// ```
///
/// The tray takes no space while the queue is empty. It doesn't show
/// ``ComposerAttachmentQueue/refusal``; an alert is a good place for that.
public struct ComposerAttachmentTray: View {
    private let queue: ComposerAttachmentQueue
    private let theme: ComposerTheme
    private let strings: ComposerAttachmentStrings
    private let onSelect: ((ComposerAttachmentQueue.Item) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - queue: The attachments to show.
    ///   - theme: The colours and metrics to use.
    ///   - strings: The texts to show and read out.
    ///   - onSelect: Called when the user taps an item that has loaded, to preview
    ///     or edit it. Without it, thumbnails aren't buttons.
    public init(
        queue: ComposerAttachmentQueue,
        theme: ComposerTheme,
        strings: ComposerAttachmentStrings = ComposerAttachmentStrings(),
        onSelect: ((ComposerAttachmentQueue.Item) -> Void)? = nil
    ) {
        self.queue = queue
        self.theme = theme
        self.strings = strings
        self.onSelect = onSelect
    }

    private var animation: Animation? { reduceMotion ? nil : .snappy(duration: 0.25) }

    public var body: some View {
        if !queue.isEmpty {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(queue.items.enumerated()), id: \.element.id) { index, item in
                            AttachmentCell(
                                item: item,
                                position: String(format: strings.position, index + 1, queue.items.count),
                                theme: theme,
                                strings: strings,
                                onSelect: onSelect,
                                onRetry: { queue.retry(id: item.id) },
                                onRemove: { queue.remove(id: item.id) }
                            )
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                    // Not on the scroll view, which would become one element without its items.
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(strings.attachments)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .animation(animation, value: queue.items.map(\.id))
                .onChange(of: queue.items.last?.id) { old, new in
                    // Shows what was just added, but stays put when the last item is removed.
                    guard let new, queue.items.contains(where: { $0.id == old }) else { return }
                    withAnimation(animation) { proxy.scrollTo(new, anchor: .trailing) }
                }
            }
        }
    }
}

/// The strings of ``ComposerAttachmentTray``, in English by default.
public struct ComposerAttachmentStrings {
    /// VoiceOver's name for the whole row.
    public var attachments = "Attachments"
    public var photo = "Photo"
    public var video = "Video"
    public var file = "File"
    /// VoiceOver's word for an item that is still loading.
    public var loading = "Loading"
    /// VoiceOver's word for an item that can be sent.
    public var ready = "Ready"
    public var failed = "Couldn't load"
    public var retry = "Retry"
    public var remove = "Remove"
    /// `%1$d` is the item's position, `%2$d` the number of items.
    public var position = "%1$d of %2$d"
    /// A title for an alert with ``message(for:)``.
    public var refusalTitle = "Some items weren't added"
    /// `%d` is the largest number of items.
    public var tooManyItems = "You can attach up to %d items."
    /// `%1$@` is the file's name, `%2$@` the largest size.
    public var namedFileTooLarge = "“%1$@” is larger than %2$@."
    /// `%@` is the largest size.
    public var fileTooLarge = "One item is larger than %@."
    /// `%1$d` is the number of files, `%2$@` the largest size.
    public var filesTooLarge = "%1$d items are larger than %2$@."

    public init() {}

    /// What was refused, in one or two sentences.
    public func message(for refusal: ComposerAttachmentRefusal) -> String {
        var sentences: [String] = []
        if refusal.excessItemCount > 0, let maximum = refusal.maximumItemCount {
            sentences.append(String(format: tooManyItems, maximum))
        }
        if refusal.oversizedItemCount > 0, let maximum = refusal.maximumFileSize {
            let size = maximum.formatted(.byteCount(style: .file))
            if refusal.oversizedItemCount > 1 {
                sentences.append(String(format: filesTooLarge, refusal.oversizedItemCount, size))
            } else if let name = refusal.oversizedNames.first {
                sentences.append(String(format: namedFileTooLarge, name, size))
            } else {
                sentences.append(String(format: fileTooLarge, size))
            }
        }
        return sentences.joined(separator: " ")
    }

    func label(for kind: ComposerAttachment.Kind) -> String {
        switch kind {
        case .image: photo
        case .video: video
        case .file: file
        }
    }
}

// MARK: - Items

private struct AttachmentCell: View {
    let item: ComposerAttachmentQueue.Item
    let position: String
    let theme: ComposerTheme
    let strings: ComposerAttachmentStrings
    let onSelect: ((ComposerAttachmentQueue.Item) -> Void)?
    let onRetry: () -> Void
    let onRemove: () -> Void

    @ScaledMetric(relativeTo: .caption) private var scaledSide: CGFloat = 76
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var side: CGFloat { min(max(scaledSide, 76), 128) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }

    /// What a tap does, if anything.
    private var action: (() -> Void)? {
        switch item.state {
        case .loading: nil
        case .ready: onSelect.map { onSelect in { onSelect(item) } }
        case .failed: item.canRetry ? onRetry : nil
        }
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let action {
                Button(action: action) { content }
                    .buttonStyle(.plain)
            } else {
                content
            }
            removeButton
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AttachmentDescription.label(for: item, strings: strings))
        .accessibilityValue(AttachmentDescription.value(for: item, position: position, strings: strings))
        .accessibilityAddTraits(action == nil ? [] : .isButton)
        .accessibilityHint(item.state == .failed && item.canRetry ? strings.retry : "")
        .accessibilityAction { action?() }
        .accessibilityAction(named: strings.remove, onRemove)
    }

    private var content: some View {
        Group {
            switch item.state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready(let attachment):
                if attachment.kind == .file {
                    fileCard(attachment)
                } else {
                    AttachmentThumbnail(attachment: attachment, side: side, theme: theme)
                }
            case .failed:
                failure
            }
        }
        .frame(width: item.kind == .file ? side * 2.5 : side, height: side)
        .background(theme.colors.bannerBackground, in: shape)
        .clipShape(shape)
        .overlay {
            if item.state == .failed {
                shape.strokeBorder(theme.colors.destructive, lineWidth: 1)
            } else {
                // Keeps the edge of a white picture visible on a white bar.
                shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
            }
        }
        .contentShape(shape)
    }

    private var failure: some View {
        VStack(spacing: 4) {
            // With large text, a card's name needs the room more.
            if item.kind != .file || !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: item.canRetry ? "arrow.clockwise" : "exclamationmark.triangle")
                    .font(.system(size: 17, weight: .semibold))
            }
            Text(item.canRetry ? strings.retry : strings.failed)
                .font(theme.fonts.caption)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            // Cards have room to say which file it is.
            if item.kind == .file, let name = item.name {
                Text(name)
                    .font(theme.fonts.caption)
                    .foregroundStyle(theme.colors.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.8)
            }
        }
        .foregroundStyle(theme.colors.destructive)
        .padding(.horizontal, 6)
        .padding(.top, item.kind == .file ? 0 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func fileCard(_ attachment: ComposerAttachment) -> some View {
        HStack(spacing: 8) {
            Image(systemName: AttachmentDescription.symbol(for: attachment.contentType))
                .font(.system(size: side * 0.32))
                .foregroundStyle(theme.accentStyle)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name ?? strings.file)
                    .foregroundStyle(.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 1 : 2)
                    .truncationMode(.middle)
                if let size = attachment.fileSize {
                    Text(size, format: .byteCount(style: .file))
                        .foregroundStyle(theme.colors.secondaryText)
                        .lineLimit(1)
                }
            }
            .font(theme.fonts.caption)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.leading, 10)
        // Clear of the remove button.
        .padding(.trailing, 28)
        .frame(maxHeight: .infinity)
    }

    private var removeButton: some View {
        Button(action: onRemove) {
            theme.icons.close
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                // Readable on any picture, in light and dark mode.
                .background(.black.opacity(0.6), in: Circle())
                .overlay { Circle().strokeBorder(.white.opacity(0.5), lineWidth: 0.5) }
                .padding(4)
                .frame(width: 44, height: 44, alignment: .topTrailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(strings.remove)
    }
}

/// The words and symbols for an item.
enum AttachmentDescription {
    /// The type and the name.
    static func label(for item: ComposerAttachmentQueue.Item, strings: ComposerAttachmentStrings) -> String {
        [strings.label(for: item.kind), item.name].compactMap { $0 }.joined(separator: ", ")
    }

    /// The state, with the length or size when there is one, and the position.
    static func value(for item: ComposerAttachmentQueue.Item, position: String, strings: ComposerAttachmentStrings) -> String {
        var parts: [String]
        switch item.state {
        case .loading: parts = [strings.loading]
        case .failed: parts = [strings.failed]
        case .ready(let attachment):
            parts = [strings.ready]
            if let duration = attachment.duration {
                parts.append(Duration.seconds(duration.rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
            } else if attachment.kind == .file, let size = attachment.fileSize {
                parts.append(size.formatted(.byteCount(style: .file)))
            }
        }
        return (parts + [position]).joined(separator: ", ")
    }

    /// "0:07", "12:30" or "1:02:03".
    static func duration(_ seconds: TimeInterval) -> String {
        let rounded = seconds.rounded()
        return Duration.seconds(rounded).formatted(.time(pattern: rounded >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    static func symbol(for type: UTType) -> String {
        if type.conforms(to: .pdf) { return "doc.richtext" }
        if type.conforms(to: .audio) { return "waveform" }
        if type.conforms(to: .archive) { return "doc.zipper" }
        if type.conforms(to: .text) { return "doc.text" }
        return "doc"
    }
}

// MARK: - Thumbnails

private struct AttachmentThumbnail: View {
    let attachment: ComposerAttachment
    let side: CGFloat
    let theme: ComposerTheme

    @State private var image: CGImage?
    @Environment(\.displayScale) private var displayScale

    private struct Request: Hashable {
        let url: URL
        let pixels: CGFloat
    }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .scaledToFill()
                    .frame(width: side, height: side)
                    .clipped()
            } else {
                // Also what stays for pictures the system can't draw.
                Image(systemName: attachment.kind == .video ? "video" : "photo")
                    .font(.system(size: side * 0.3))
                    .foregroundStyle(theme.colors.secondaryText)
            }
        }
        .frame(width: side, height: side)
        .overlay(alignment: .bottomLeading) {
            if let duration = attachment.duration {
                Text(AttachmentDescription.duration(duration))
                    .font(theme.fonts.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.black.opacity(0.6), in: Capsule())
                    .padding(4)
            }
        }
        .task(id: Request(url: attachment.fileURL, pixels: side * displayScale)) {
            let thumbnail = await AttachmentThumbnailMaker.thumbnail(of: attachment, side: side * displayScale)
            if !Task.isCancelled { image = thumbnail }
        }
    }
}

enum AttachmentThumbnailMaker {
    /// A picture that covers a square of `side` pixels, or `nil` if the system can't draw the file.
    @concurrent static func thumbnail(of attachment: ComposerAttachment, side: CGFloat) async -> CGImage? {
        let longSide = longSide(covering: side, pixelSize: attachment.pixelSize)
        if attachment.kind == .video {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: attachment.fileURL))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: longSide, height: longSide)
            return try? await generator.image(at: .zero).image
        }
        guard let source = CGImageSourceCreateWithURL(attachment.fileURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longSide,
        ] as CFDictionary)
    }

    /// How long the long side must be for the short one to be `side`. Panoramas stay
    /// a little blurry rather than taking a lot of memory.
    static func longSide(covering side: CGFloat, pixelSize: CGSize?) -> CGFloat {
        guard let pixelSize, min(pixelSize.width, pixelSize.height) > 0 else { return side * 2 }
        let ratio = max(pixelSize.width, pixelSize.height) / min(pixelSize.width, pixelSize.height)
        return (side * min(ratio, 4)).rounded(.up)
    }
}
#endif
