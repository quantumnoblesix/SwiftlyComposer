#if canImport(UIKit)
import AVFoundation
import ImageIO
import PhotosUI
import SwiftUI
import Synchronization
import UniformTypeIdentifiers

/// A photo, video or file picked from the "+" menu, copied to a temporary file.
public struct ComposerAttachment: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case image
        case video
        case file
    }

    public var kind: Kind
    /// A copy in the temporary directory, yours to move or delete.
    public var fileURL: URL
    public var contentType: UTType
    /// The size of an image or video in pixels, the way up it is shown.
    /// Like ``duration`` and ``fileSize``, filled in by ``ComposerAttachmentQueue``.
    public var pixelSize: CGSize?
    /// The length of a video in seconds.
    public var duration: TimeInterval?
    /// The size of the file in bytes.
    public var fileSize: Int64?

    public init(kind: Kind, fileURL: URL, contentType: UTType, pixelSize: CGSize? = nil, duration: TimeInterval? = nil, fileSize: Int64? = nil) {
        self.kind = kind
        self.fileURL = fileURL
        self.contentType = contentType
        self.pixelSize = pixelSize
        self.duration = duration
        self.fileSize = fileSize
    }

    init(fileURL: URL, contentType: UTType) {
        self.init(kind: Kind(contentType), fileURL: fileURL, contentType: contentType)
    }
}

extension ComposerAttachment.Kind {
    init(_ type: UTType) {
        self = type.conforms(to: .image) ? .image : type.conforms(to: .movie) ? .video : .file
    }
}

/// An item of the "+" menu: one of the built-in actions or your own.
///
/// ```swift
/// ComposerBar(viewModel: composer) { send($0) }
///     .attachmentActions([
///         .photoLibrary,
///         .camera.title("Take Photo"),
///         .custom(id: "location", title: "Location", image: Image(systemName: "location")) { shareLocation() },
///         .textFormatting,
///     ])
///     .onAttachments { attachments in upload(attachments) }
/// ```
///
/// The photo library, camera and files actions are shown only once the bar
/// has an ``ComposerBar/onAttachments(_:)`` handler to receive what is picked.
public struct ComposerAttachmentAction: Identifiable {
    public enum Kind {
        /// Picks photos and videos with the system picker; needs no permission.
        case photoLibrary
        /// Takes a photo (and a video when the app can record audio). Needs
        /// `NSCameraUsageDescription` in the app's Info.plist; hidden without
        /// it and on devices without a camera.
        case camera
        /// Picks files with the document picker.
        case files
        /// Shows or hides the formatting toolbar.
        case textFormatting
        /// Runs your code.
        case custom(@MainActor () -> Void)
    }

    public let id: String
    public var kind: Kind
    /// The title, or the theme's string for built-in actions when `nil`.
    public var title: String?
    /// The icon, or the theme's icon for built-in actions when `nil`.
    public var image: Image?
    public var role: ButtonRole?

    public init(id: String, kind: Kind, title: String? = nil, image: Image? = nil, role: ButtonRole? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.image = image
        self.role = role
    }

    public static var photoLibrary: Self { Self(id: "photoLibrary", kind: .photoLibrary) }
    public static var camera: Self { Self(id: "camera", kind: .camera) }
    public static var files: Self { Self(id: "files", kind: .files) }
    public static var textFormatting: Self { Self(id: "textFormatting", kind: .textFormatting) }

    /// An action of your own, such as sharing a location or creating a poll.
    public static func custom(id: String, title: String, image: Image? = nil, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) -> Self {
        Self(id: id, kind: .custom(action), title: title, image: image, role: role)
    }

    /// The menu used when the app doesn't choose: photos, camera, files and text formatting.
    public static var defaults: [Self] { [.photoLibrary, .camera, .files, .textFormatting] }

    /// The same action with another title.
    public func title(_ title: String) -> Self {
        var action = self
        action.title = title
        return action
    }

    /// The same action with another icon.
    public func image(_ image: Image) -> Self {
        var action = self
        action.image = image
        return action
    }

    var needsAttachmentHandler: Bool {
        switch kind {
        case .photoLibrary, .camera, .files: true
        case .textFormatting, .custom: false
        }
    }

    func resolvedTitle(_ strings: ComposerStrings) -> String {
        if let title { return title }
        switch kind {
        case .photoLibrary: return strings.photoLibrary
        case .camera: return strings.camera
        case .files: return strings.files
        case .textFormatting: return strings.formatting
        case .custom: return id
        }
    }

    func resolvedImage(_ icons: ComposerTheme.Icons) -> Image? {
        if let image { return image }
        switch kind {
        case .photoLibrary: return icons.photoLibrary
        case .camera: return icons.camera
        case .files: return icons.files
        case .textFormatting: return icons.formatting
        case .custom: return nil
        }
    }
}

/// What the "+" button is.
public enum ComposerLeadingButton {
    /// A menu of ``ComposerAttachmentAction``s, or a formatting toggle when
    /// the only action is text formatting.
    case menu
    /// No button.
    case hidden
}

// MARK: - Pickers

/// A file in the temporary directory that is deleted together with this object, unless it is
/// kept. Whatever drops a load halfway, no file stays behind. Files elsewhere are never deleted.
final class TemporaryFile: Sendable {
    let url: URL
    private let isOwned: Mutex<Bool>

    init(_ url: URL) {
        self.url = url
        // Compares directories, because links in the path of a file not written yet aren't resolved.
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        let directory = url.standardizedFileURL.deletingLastPathComponent().resolvingSymlinksInPath().path
        isOwned = Mutex(url.isFileURL && (directory + "/").hasPrefix(temporary + "/"))
    }

    deinit { delete() }

    /// Leaves the file to whoever has its URL.
    func keep() {
        isOwned.withLock { $0 = false }
    }

    func delete() {
        let wasOwned = isOwned.withLock { isOwned in
            defer { isOwned = false }
            return isOwned
        }
        guard wasOwned else { return }
        try? FileManager.default.removeItem(at: url)
        // Copies sit in a directory of their own; `rmdir` leaves it alone when it isn't empty.
        let directory = url.deletingLastPathComponent()
        if UUID(uuidString: directory.lastPathComponent) != nil { rmdir(directory.path) }
    }
}

/// An attachment whose file is deleted unless it is kept.
struct LoadedAttachment: Sendable {
    var attachment: ComposerAttachment
    let file: TemporaryFile

    init(_ attachment: ComposerAttachment) {
        self.attachment = attachment
        file = TemporaryFile(attachment.fileURL)
    }

    /// Hands the file over with the attachment.
    func keep() -> ComposerAttachment {
        file.keep()
        return attachment
    }
}

enum AttachmentLoadingError: Error {
    case tooLarge
    case unreadable
}

enum AttachmentLoader {
    /// Copies picked photos and videos to temporary files.
    static func load(_ items: [PhotosPickerItem]) async -> [ComposerAttachment] {
        var attachments: [ComposerAttachment] = []
        for item in items {
            if let loaded = try? await load(item) { attachments.append(loaded.keep()) }
        }
        return attachments
    }

    /// Copies a picked photo or video to a temporary file.
    @concurrent static func load(_ item: PhotosPickerItem, maximumFileSize: Int64? = nil) async throws -> LoadedAttachment {
        let types = item.supportedContentTypes
        do {
            if let movie = try await item.loadTransferable(type: PickedMovie.self) {
                let loaded = LoadedAttachment(ComposerAttachment(kind: .video, fileURL: movie.file.url, contentType: movie.contentType))
                // From here on `loaded` owns the file.
                movie.file.keep()
                try checkSize(of: movie.file.url, maximum: maximumFileSize)
                return loaded
            }
        } catch {
            // Photos end up here. A video's data would only pass for a broken photo.
            let isVideo = types.contains { $0.conforms(to: .movie) } && !types.contains { $0.conforms(to: .image) }
            if isVideo || error is AttachmentLoadingError { throw error }
        }
        guard let data = try await item.loadTransferable(type: Data.self) else { throw AttachmentLoadingError.unreadable }
        if let maximumFileSize, data.count > maximumFileSize { throw AttachmentLoadingError.tooLarge }
        let type = types.first { $0.conforms(to: .image) } ?? .image
        return LoadedAttachment(ComposerAttachment(kind: .image, fileURL: try write(data, as: type), contentType: type))
    }

    /// Copies files from the document picker, which are only readable for a moment.
    static func load(_ urls: [URL]) -> [ComposerAttachment] {
        urls.compactMap { try? load($0).keep() }
    }

    /// Copies a file to a temporary file, unless it is too large.
    static func load(_ url: URL, maximumFileSize: Int64? = nil) throws -> LoadedAttachment {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        try checkSize(of: url, maximum: maximumFileSize)
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? UTType(filenameExtension: url.pathExtension) ?? .data
        return LoadedAttachment(ComposerAttachment(fileURL: try copyToTemporaryDirectory(url), contentType: type))
    }

    static func checkSize(of url: URL, maximum: Int64?) throws {
        if let maximum, let size = fileSize(of: url), size > maximum { throw AttachmentLoadingError.tooLarge }
    }

    /// The size of a file, or of everything in a package such as a Pages document.
    static func fileSize(of url: URL) -> Int64? {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isDirectoryKey]
        // Values cached by the URL may be from before the file was written.
        guard let values = try? URL(fileURLWithPath: url.path).resourceValues(forKeys: keys) else { return nil }
        guard values.isDirectory == true else { return values.fileSize.map(Int64.init) }
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        return files?.reduce(Int64(0)) { total, file in
            total + Int64((try? (file as? URL)?.resourceValues(forKeys: keys).fileSize) ?? 0)
        }
    }

    /// The types to accept in SwiftUI's `onDrop(of:)`. `.data` is there for files of any
    /// kind and matches text too, so check `isComposerAttachment` before taking a drop.
    static let dropTypes: [UTType] = [.image, .movie, .audio, .pdf, .fileURL, .data]

    /// Copies pasted or dropped files to temporary files, in order. Skips what
    /// isn't an attachment and what fails to load.
    @MainActor static func load(_ providers: [NSItemProvider]) async -> [ComposerAttachment] {
        await startLoading(providers).value
    }

    /// Like `load(_:)`, but every load has started when this returns.
    /// A drop's data can only be requested while the drop is being handled, so call this
    /// directly in the drop handler and wait for the task afterwards.
    @MainActor static func startLoading(_ providers: [NSItemProvider]) -> Task<[ComposerAttachment], Never> {
        let loads = providers.filter(\.isComposerAttachment).map { startLoading($0) }
        return Task {
            var attachments: [ComposerAttachment] = []
            for load in loads {
                for await result in load {
                    if let loaded = try? result.get() { attachments.append(loaded.keep()) }
                }
            }
            return attachments
        }
    }

    /// Starts loading one provider before returning. The stream has one result; cancelling
    /// the task that waits for it cancels the load.
    @MainActor static func startLoading(_ provider: NSItemProvider, maximumFileSize: Int64? = nil) -> AsyncStream<Result<LoadedAttachment, any Error>> {
        let (stream, continuation) = AsyncStream.makeStream(of: Result<LoadedAttachment, any Error>.self)
        let suggestedName = provider.suggestedName
        let progress: Progress
        // The system deletes the file when the completion handler returns, so it's copied there.
        if let type = provider.composerFileType {
            progress = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                continuation.yield(Result {
                    guard let url else { throw error ?? AttachmentLoadingError.unreadable }
                    try checkSize(of: url, maximum: maximumFileSize)
                    return try copy(url, as: type, suggestedName: suggestedName)
                })
                continuation.finish()
            }
        } else {
            progress = provider.loadObject(ofClass: URL.self) { url, error in
                continuation.yield(Result {
                    guard let url, url.isFileURL else { throw error ?? AttachmentLoadingError.unreadable }
                    return try load(url, maximumFileSize: maximumFileSize)
                })
                continuation.finish()
            }
        }
        continuation.onTermination = { termination in
            if case .cancelled = termination { progress.cancel() }
        }
        return stream
    }

    private static func copy(_ url: URL, as type: UTType, suggestedName: String?) throws -> LoadedAttachment {
        let name = fileName(suggestedName ?? url.lastPathComponent, for: type, fallbackExtension: url.pathExtension)
        let copy = try copyToTemporaryDirectory(url, named: name)
        var contentType = type
        // A general type, such as "image" or "data", says less than the file's extension.
        if type.preferredFilenameExtension == nil,
           let specific = UTType(filenameExtension: copy.pathExtension, conformingTo: type), specific.isDeclared {
            contentType = specific
        }
        return LoadedAttachment(ComposerAttachment(fileURL: copy, contentType: contentType))
    }

    /// A safe file name with an extension that fits the type. Suggested names often have
    /// none, or the extension of another representation ("photo.heic" loaded as JPEG).
    static func fileName(_ suggestedName: String, for type: UTType, fallbackExtension: String = "") -> String {
        var name = suggestedName.replacingOccurrences(of: "/", with: "-")
        if ["", ".", ".."].contains(name) { name = "attachment" }
        guard let typeExtension = type.preferredFilenameExtension ?? (fallbackExtension.isEmpty ? nil : fallbackExtension) else { return name }
        let current = (name as NSString).pathExtension
        if !current.isEmpty, let currentType = UTType(filenameExtension: current), currentType.isDeclared {
            // A general type fits any known extension.
            if type.preferredFilenameExtension == nil || currentType.conforms(to: type) { return name }
            if currentType.conforms(to: .image), type.conforms(to: .image) {
                name = (name as NSString).deletingPathExtension
            }
        }
        return current.lowercased() == typeExtension.lowercased() ? name : "\(name).\(typeExtension)"
    }

    static func write(_ data: Data, as type: UTType) throws -> URL {
        let url = uniqueTemporaryURL(extension: type.preferredFilenameExtension ?? "dat")
        try data.write(to: url)
        return url
    }

    static func copyToTemporaryDirectory(_ url: URL, named name: String? = nil) throws -> URL {
        let copy = try newTemporaryURL(named: name ?? url.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
            throw error
        }
        return copy
    }

    /// A place for a file with this name, in a directory of its own.
    static func newTemporaryURL(named name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(name)
    }

    static func uniqueTemporaryURL(extension pathExtension: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("attachment-\(UUID().uuidString).\(pathExtension)")
    }
}

extension NSItemProvider {
    /// Whether this is a file to attach: an image, movie, audio, PDF, file URL or any other
    /// file. Text and web links aren't; the text view inserts those itself.
    var isComposerAttachment: Bool {
        composerFileType != nil || hasFileURL
    }

    /// The registered type to load as a file, or `nil` when there is only a file URL or no
    /// file at all. Providers list their types from the most to the least faithful.
    var composerFileType: UTType? {
        let types = registeredContentTypes
        let media = types.filter { type in
            [UTType.image, .movie, .audio, .pdf].contains { type.conforms(to: $0) }
        }
        // Types without a file extension can be an app's private format, such as UIKit's archived image.
        if let type = media.first(where: { $0.preferredFilenameExtension != nil }) ?? media.first { return type }

        // `.url`, web archives and RTFD are data too, but the text view inserts them.
        let inserted: [UTType] = [.text, .url, .webArchive, .rtfd, .flatRTFD]
        let isInserted = { (type: UTType) in inserted.contains { type.conforms(to: $0) } }
        // With a file URL the text is the file's, or its path, and not something to insert.
        guard hasFileURL || !types.contains(where: isInserted) else { return nil }
        let files = types.filter { $0.conforms(to: .data) && !isInserted($0) }
        return files.first { $0.preferredFilenameExtension != nil } ?? files.first
    }

    private var hasFileURL: Bool {
        registeredContentTypes.contains { $0.conforms(to: .fileURL) }
    }
}

/// A video from the photo picker, copied out of the picker's temporary file.
private struct PickedMovie: Transferable {
    let file: TemporaryFile
    let contentType: UTType

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = try AttachmentLoader.copyToTemporaryDirectory(received.file)
            let type = UTType(filenameExtension: copy.pathExtension) ?? .movie
            return PickedMovie(file: TemporaryFile(copy), contentType: type)
        }
    }
}

// MARK: - Metadata

/// Reads the size and duration of attachments and removes where they were taken.
enum AttachmentMetadata {
    /// Fills in the attachment's optional properties and, if asked to, removes the location
    /// of images and videos. The given file is never changed: without the location it is a new one.
    ///
    /// Throws when an image's location can't be removed. A video keeps its location if its
    /// container can't be rewritten without encoding it again, or if it is in a timed track.
    @concurrent static func prepare(_ loaded: LoadedAttachment, removingLocation: Bool) async throws -> LoadedAttachment {
        var loaded = loaded
        let url = loaded.attachment.fileURL
        guard FileManager.default.isReadableFile(atPath: url.path) else { throw AttachmentLoadingError.unreadable }

        let kind = ComposerAttachment.Kind(loaded.attachment.contentType)
        switch kind == .file ? loaded.attachment.kind : kind {
        case .image:
            if removingLocation, let data = try? Data(contentsOf: url, options: .mappedIfSafe), let cleaned = gifWithoutLocation(data) {
                let file = TemporaryFile(try AttachmentLoader.newTemporaryURL(named: url.lastPathComponent))
                try cleaned.write(to: file.url)
                loaded = loaded.replacingFile(with: file)
            }
            let url = loaded.attachment.fileURL
            // Images the system can't read, such as SVG, stay as they are.
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else { break }
            loaded.attachment.pixelSize = pixelSize(of: source)
            if removingLocation, hasLocation(source) {
                loaded = loaded.replacingFile(with: try removeLocation(from: source, named: url.lastPathComponent))
            }
        case .video:
            let asset = AVURLAsset(url: url)
            if let track = try? await asset.loadTracks(withMediaType: .video).first,
               let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
                let shown = CGRect(origin: .zero, size: size).applying(transform)
                loaded.attachment.pixelSize = CGSize(width: shown.width.rounded(), height: shown.height.rounded())
            }
            if let duration = try? await asset.load(.duration).seconds, duration.isFinite {
                loaded.attachment.duration = duration
            }
            if removingLocation, let file = await removeLocation(from: asset, type: loaded.attachment.contentType) {
                loaded = loaded.replacingFile(with: file)
            }
        case .file:
            break
        }
        try Task.checkCancellation()
        loaded.attachment.fileSize = AttachmentLoader.fileSize(of: loaded.attachment.fileURL)
        return loaded
    }

    // MARK: Images

    private static func properties(of source: CGImageSource, at index: Int) -> [CFString: Any] {
        CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
    }

    private static func orientation(of source: CGImageSource, at index: Int) -> Int {
        properties(of: source, at: index)[kCGImagePropertyOrientation] as? Int ?? 1
    }

    static func pixelSize(of source: CGImageSource) -> CGSize? {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let properties = properties(of: source, at: index)
        guard let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        // Orientations 5 to 8 are on their side.
        return orientation(of: source, at: index) > 4 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// Whether any of the images has GPS data, in EXIF or XMP.
    static func hasLocation(_ source: CGImageSource) -> Bool {
        // GIF and PNG have one set of metadata for all frames, of which there can be many.
        let isShared = [UTType.gif, .png].contains { CGImageSourceGetType(source) as String? == $0.identifier }
        return (0..<(isShared ? 1 : CGImageSourceGetCount(source))).contains { index in
            properties(of: source, at: index)[kCGImagePropertyGPSDictionary] != nil
                || !locationTags(in: CGImageSourceCopyMetadataAtIndex(source, index, nil)).isEmpty
        }
    }

    /// A GIF without the XMP metadata that has GPS data, or `nil` if there is none. ImageIO
    /// on iOS 18 doesn't see it. The rest of the file, pixels included, stays the same.
    static func gifWithoutLocation(_ data: Data) -> Data? {
        guard data.starts(with: Data("GIF8".utf8)) else { return nil }
        let marker = Data([0x21, 0xFF, 0x0B]) + Data("XMP DataXMP".utf8)
        var located: [Range<Data.Index>] = []
        var position = data.startIndex
        while let start = data.range(of: marker, in: position..<data.endIndex) {
            // Parts follow, each led by its length, up to an empty one. XMP isn't divided
            // that way, but ends so that skipping through it arrives there, too.
            position = start.upperBound
            while position < data.endIndex, data[position] != 0 { position += Int(data[position]) + 1 }
            position = min(position + 1, data.endIndex)
            let block = start.lowerBound..<position
            if data.range(of: Data("GPS".utf8), in: block) != nil { located.append(block) }
        }
        guard !located.isEmpty else { return nil }
        var result = data
        for block in located.reversed() { result.removeSubrange(block) }
        return result
    }

    private static func locationTags(in metadata: CGImageMetadata?) -> [String] {
        guard let metadata else { return [] }
        var paths: [String] = []
        CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { path, _ in
            if (path as String).contains("GPS") { paths.append(path as String) }
            return true
        }
        return paths
    }

    /// Writes the image to a new file without GPS data.
    private static func removeLocation(from source: CGImageSource, named name: String) throws -> TemporaryFile {
        guard let type = CGImageSourceGetType(source) else { throw AttachmentLoadingError.unreadable }
        let file = TemporaryFile(try AttachmentLoader.newTemporaryURL(named: name))
        // ImageIO can report success and leave the location in, so every result is read back.
        if copyPixels(of: source, type: type, to: file.url), isSame(file.url, as: source) { return file }
        // PNG loses nothing by this; AVIF is encoded again.
        if encode(source, type: type, to: file.url), isSame(file.url, as: source) { return file }

        // Types ImageIO only reads, such as WebP and RAW.
        guard CGImageSourceGetCount(source) == 1 else { throw AttachmentLoadingError.unreadable }
        let hasAlpha = properties(of: source, at: 0)[kCGImagePropertyHasAlpha] as? Bool ?? false
        let newType: UTType = hasAlpha ? .png : .jpeg
        let newName = (name as NSString).deletingPathExtension + (hasAlpha ? ".png" : ".jpeg")
        let converted = TemporaryFile(try AttachmentLoader.newTemporaryURL(named: newName))
        guard encode(source, type: newType.identifier as CFString, to: converted.url), isSame(converted.url, as: source) else {
            throw AttachmentLoadingError.unreadable
        }
        return converted
    }

    /// Changes the metadata only. Works for JPEG, HEIC and TIFF.
    private static func copyPixels(of source: CGImageSource, type: CFString, to url: URL) -> Bool {
        // `kCGImageMetadataShouldExcludeGPS` alone does nothing for HEIC and loses a JPEG's orientation.
        guard let original = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
              let metadata = CGImageMetadataCreateMutableCopy(original),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, type, CGImageSourceGetCount(source), nil) else { return false }
        for path in locationTags(in: metadata) { CGImageMetadataRemoveTagWithPath(metadata, nil, path as CFString) }
        return CGImageDestinationCopyImageSource(destination, source, [kCGImageDestinationMetadata: metadata] as CFDictionary, nil)
    }

    /// Writes every frame again, with its orientation, colour profile and timing.
    private static func encode(_ source: CGImageSource, type: CFString, to url: URL) -> Bool {
        let count = CGImageSourceGetCount(source)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type, count, nil) else { return false }
        // How often an animation repeats.
        if let properties = CGImageSourceCopyProperties(source, nil) { CGImageDestinationSetProperties(destination, properties) }
        let options = [
            kCGImagePropertyGPSDictionary: kCFNull as Any,
            kCGImageMetadataShouldExcludeGPS: true,
            kCGImageDestinationLossyCompressionQuality: 0.95,
        ] as CFDictionary
        for index in 0..<count { CGImageDestinationAddImageFromSource(destination, source, index, options) }
        return CGImageDestinationFinalize(destination)
    }

    /// Whether the file has the frames and orientation of the source, and no location.
    private static func isSame(_ url: URL, as source: CGImageSource) -> Bool {
        guard let result = CGImageSourceCreateWithURL(url as CFURL, nil) else { return false }
        return CGImageSourceGetCount(result) == CGImageSourceGetCount(source)
            && !hasLocation(result)
            && orientation(of: result, at: 0) == orientation(of: source, at: 0)
    }

    // MARK: Videos

    /// Copies the video's tracks to a new file without its location. `nil` if it has none or
    /// can't be copied as it is.
    private static func removeLocation(from asset: AVURLAsset, type: UTType) async -> TemporaryFile? {
        let metadata = await metadata(of: asset)
        guard metadata.contains(where: isLocation),
              let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else { return nil }
        // The type can be a general one, such as "movie", and an `AVFileType` is a type identifier.
        let types = [UTType(filenameExtension: asset.url.pathExtension), type].compactMap { $0 }.map { AVFileType($0.identifier) }
        guard let fileType = types.first(where: session.supportedFileTypes.contains),
              let url = try? AttachmentLoader.newTemporaryURL(named: asset.url.lastPathComponent) else { return nil }
        let file = TemporaryFile(url)
        let rest = metadata.filter { !isLocation($0) }
        // Without any metadata the session would copy the original's.
        if rest.isEmpty { session.metadataItemFilter = .forSharing() } else { session.metadata = rest }
        do {
            try await session.export(to: url, as: fileType)
        } catch {
            return nil
        }
        let copy = AVURLAsset(url: url)
        guard let tracks = try? await copy.load(.tracks), let originals = try? await asset.load(.tracks),
              tracks.count == originals.count, await !self.metadata(of: copy).contains(where: isLocation) else { return nil }
        return file
    }

    static func hasLocation(_ asset: AVAsset) async -> Bool {
        await metadata(of: asset).contains(where: isLocation)
    }

    private static func metadata(of asset: AVAsset) async -> [AVMetadataItem] {
        var items: [AVMetadataItem] = []
        for format in (try? await asset.load(.availableMetadataFormats)) ?? [] {
            items += (try? await asset.loadMetadata(for: format)) ?? []
        }
        return items
    }

    private static func isLocation(_ item: AVMetadataItem) -> Bool {
        if item.commonKey == .commonKeyLocation { return true }
        // "com.apple.quicktime.location.…", 3GPP's "loci" and QuickTime's "©xyz".
        let identifier = item.identifier?.rawValue.lowercased() ?? ""
        return ["location", "/loci", "xyz"].contains { identifier.contains($0) }
    }
}

extension LoadedAttachment {
    /// The same attachment in another file, whose type may be another one too.
    fileprivate func replacingFile(with newFile: TemporaryFile) -> LoadedAttachment {
        var attachment = attachment
        if newFile.url.pathExtension != attachment.fileURL.pathExtension {
            attachment.contentType = UTType(filenameExtension: newFile.url.pathExtension) ?? attachment.contentType
        }
        attachment.fileURL = newFile.url
        return LoadedAttachment(attachment, file: newFile)
    }

    private init(_ attachment: ComposerAttachment, file: TemporaryFile) {
        self.attachment = attachment
        self.file = file
    }
}

/// The system camera, returning a photo or video as an attachment.
struct CameraPicker: UIViewControllerRepresentable {
    let onPick: (ComposerAttachment?) -> Void

    /// Whether the camera can be offered: the device has one and the app explains why it needs it.
    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
            && Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        var types = [UTType.image.identifier]
        // Videos record sound, which needs the microphone description too.
        if Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil {
            types.append(UTType.movie.identifier)
        }
        picker.mediaTypes = types
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPick: (ComposerAttachment?) -> Void

        init(onPick: @escaping (ComposerAttachment?) -> Void) {
            self.onPick = onPick
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let movie = info[.mediaURL] as? URL, let copy = try? AttachmentLoader.copyToTemporaryDirectory(movie) {
                onPick(ComposerAttachment(kind: .video, fileURL: copy, contentType: UTType(filenameExtension: copy.pathExtension) ?? .movie))
            } else if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9),
                      let url = try? AttachmentLoader.write(data, as: .jpeg) {
                onPick(ComposerAttachment(kind: .image, fileURL: url, contentType: .jpeg))
            } else {
                onPick(nil)
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onPick(nil)
        }
    }
}
#endif
