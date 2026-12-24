#if canImport(UIKit)
import Foundation
import Observation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Files picked for the next message, waiting to be sent together.
///
/// Items appear at once, in the order they were picked, and load in the background.
/// Show them with ``ComposerAttachmentTray`` and take them when the user sends:
///
/// ```swift
/// let queue = ComposerAttachmentQueue(maximumItemCount: 10)
/// queue.add(photos: pickedItems)
/// // ... when the user sends and `queue.isLoading` is false:
/// upload(queue.takeReadyAttachments(), caption: message)
/// ```
///
/// The queue owns its files in the temporary directory. It deletes them when an item is
/// removed or refused, and when the queue itself goes away, but never after
/// ``takeReadyAttachments()``. Files outside the temporary directory are never deleted.
@MainActor @Observable public final class ComposerAttachmentQueue {
    /// A file in the queue.
    public struct Item: Identifiable, Hashable, Sendable {
        public enum State: Hashable, Sendable {
            case loading
            case ready(ComposerAttachment)
            case failed
        }

        /// Stays the same while the item loads, moves or is retried.
        public let id: UUID
        public internal(set) var state: State
        /// What the item is. Before it has loaded, what its source says it is.
        public internal(set) var kind: ComposerAttachment.Kind
        /// The file's name, or `nil` when it has none worth showing, as for photos from the library.
        public internal(set) var name: String?
        /// Whether ``ComposerAttachmentQueue/retry(id:)`` can load a failed item again.
        public internal(set) var canRetry: Bool

        /// The loaded file, or `nil` while loading and after a failure.
        public var attachment: ComposerAttachment? {
            if case .ready(let attachment) = state { attachment } else { nil }
        }
    }

    /// The items in the order they will be sent.
    public private(set) var items: [Item] = []

    /// What wasn't added because of a limit, or `nil`. Each addition starts afresh; set it to
    /// `nil` once the user has seen it. ``ComposerAttachmentStrings/message(for:)`` puts it in words.
    public var refusal: ComposerAttachmentRefusal?

    /// The most items the queue holds, or `nil` for no limit. Applies to what is added from then on.
    public var maximumItemCount: Int?

    /// The largest file accepted, in bytes, or `nil` for no limit. Applies to what is added from then on.
    public var maximumFileSize: Int64?

    /// Whether to remove the place where images and videos were taken before they become ready.
    ///
    /// JPEG, HEIC, TIFF, PNG and GIF images keep their exact pixels. AVIF images are encoded
    /// again, and types the system can't write, such as WebP and RAW, become JPEG or PNG; this
    /// happens only if they have a location. An image whose location can't be removed fails.
    /// Videos are never encoded again: one that can't be copied without its location keeps it,
    /// and so does one that records its location in a timed track.
    public var removesLocation: Bool

    @ObservationIgnored private var loads: [Item.ID: Load] = [:]

    /// Where an item comes from, and what has been loaded of it.
    private struct Load {
        /// `nil` once the item is ready.
        var source: Source?
        var task: Task<Void, Never>?
        var file: TemporaryFile?
    }

    fileprivate enum Source {
        case provider(NSItemProvider, canRetry: Bool)
        case photo(PhotosPickerItem)
        case file(URL)
        case attachment(LoadedAttachment)
    }

    public init(maximumItemCount: Int? = nil, maximumFileSize: Int64? = nil, removesLocation: Bool = true) {
        self.maximumItemCount = maximumItemCount
        self.maximumFileSize = maximumFileSize
        self.removesLocation = removesLocation
    }

    // MARK: - State

    public var isEmpty: Bool { items.isEmpty }

    /// Whether any item is still loading.
    public var isLoading: Bool { items.contains { $0.state == .loading } }

    /// Whether any item failed to load.
    public var hasFailures: Bool { items.contains { $0.state == .failed } }

    /// The files that have loaded, in order. They still belong to the queue: use
    /// ``takeReadyAttachments()`` to send them.
    public var readyAttachments: [ComposerAttachment] { items.compactMap(\.attachment) }

    /// How many more items fit, or `nil` for no limit, e.g. for the photo picker's `maxSelectionCount`.
    public var remainingItemCount: Int? { maximumItemCount.map { max(0, $0 - items.count) } }

    // MARK: - Adding

    /// Adds pasted or dropped files. Text and web links are skipped.
    ///
    /// Every load has started when this returns, because a drop's data can't be requested
    /// later: call it directly in the drop handler.
    ///
    /// - Parameters:
    ///   - providers: What was pasted or dropped.
    ///   - canRetry: Whether failed items can be loaded again. Pass `true` for
    ///     pasted files and `false` for dropped ones.
    public func add(providers: [NSItemProvider], canRetry: Bool = false) {
        append(providers.filter(\.isComposerAttachment).map { .provider($0, canRetry: canRetry) })
    }

    /// Adds photos and videos from the photo picker.
    public func add(photos: [PhotosPickerItem]) {
        append(photos.map(Source.photo))
    }

    /// Adds copies of files, such as those from the document picker. The originals stay where they are.
    public func add(files: [URL]) {
        append(files.map(Source.file))
    }

    /// Adds a finished attachment, such as a photo from the camera, or one that couldn't be sent.
    /// If its file is in the temporary directory, it now belongs to the queue.
    public func add(_ attachment: ComposerAttachment) {
        append([.attachment(LoadedAttachment(attachment))])
    }

    private func append(_ sources: [Source]) {
        guard !sources.isEmpty else { return }
        refusal = nil
        let accepted = sources.prefix(remainingItemCount ?? sources.count)
        if let maximumItemCount, accepted.count < sources.count {
            refuse {
                $0.maximumItemCount = maximumItemCount
                $0.excessItemCount += sources.count - accepted.count
            }
        }
        for source in accepted {
            let item = Item(id: UUID(), state: .loading, kind: source.kind, name: source.name, canRetry: source.canRetry)
            items.append(item)
            loads[item.id] = Load(source: source)
            startLoading(item.id)
        }
    }

    private func refuse(_ update: (inout ComposerAttachmentRefusal) -> Void) {
        var refusal = refusal ?? ComposerAttachmentRefusal()
        update(&refusal)
        self.refusal = refusal
    }

    // MARK: - Changing

    /// Loads a failed item again. Does nothing if its source doesn't allow it.
    public func retry(id: Item.ID) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].state == .failed, items[index].canRetry else { return }
        items[index].state = .loading
        startLoading(id)
    }

    /// Removes an item and deletes its file, also while it is loading.
    public func remove(id: Item.ID) {
        items.removeAll { $0.id == id }
        discard(loads.removeValue(forKey: id))
    }

    /// Removes every item and deletes their files.
    public func removeAll() {
        items = []
        refusal = nil
        let discarded = loads.values
        loads = [:]
        discarded.forEach(discard)
    }

    /// Moves an item to another position, counted without the item itself.
    public func move(id: Item.ID, to index: Int) {
        guard let current = items.firstIndex(where: { $0.id == id }) else { return }
        var reordered = items
        let item = reordered.remove(at: current)
        reordered.insert(item, at: min(max(index, 0), reordered.count))
        items = reordered
    }

    /// Hands over the files that have loaded, in order, and removes them from the queue.
    ///
    /// From now on the files are yours to move or delete. Items that are loading or have
    /// failed stay in the queue, so nothing the user picked disappears unnoticed: check
    /// ``isLoading`` and ``hasFailures`` before sending.
    public func takeReadyAttachments() -> [ComposerAttachment] {
        let taken = items.filter { $0.attachment != nil }
        items.removeAll { $0.attachment != nil }
        for item in taken { loads.removeValue(forKey: item.id)?.file?.keep() }
        return taken.compactMap(\.attachment)
    }

    // MARK: - Loading

    private func startLoading(_ id: Item.ID) {
        guard let source = loads[id]?.source else { return }
        let load = load(source)
        loads[id]?.task = Task { [weak self, removesLocation, maximumFileSize] in
            let result: Result<LoadedAttachment, any Error>
            do {
                let loaded = try await AttachmentMetadata.prepare(try await load(), removingLocation: removesLocation)
                // Again, for sources that don't tell the size in advance.
                if let maximumFileSize, let size = loaded.attachment.fileSize, size > maximumFileSize { throw AttachmentLoadingError.tooLarge }
                result = .success(loaded)
            } catch {
                result = .failure(error)
            }
            // Without the queue or the item, the file is deleted along with the result.
            self?.finishLoading(id, result, maximumFileSize: maximumFileSize)
        }
    }

    /// Starts loading right away where that matters, and returns what waits for the result.
    private func load(_ source: Source) -> @Sendable () async throws -> LoadedAttachment {
        let maximumFileSize = maximumFileSize
        switch source {
        case .provider(let provider, _):
            let results = AttachmentLoader.startLoading(provider, maximumFileSize: maximumFileSize)
            return {
                for await result in results { return try result.get() }
                throw CancellationError()
            }
        case .photo(let item):
            return { try await AttachmentLoader.load(item, maximumFileSize: maximumFileSize) }
        case .file(let url):
            // Files from the document picker are only sure to be readable now.
            let accessing = url.startAccessingSecurityScopedResource()
            return { @concurrent in
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                try Task.checkCancellation()
                return try AttachmentLoader.load(url, maximumFileSize: maximumFileSize)
            }
        case .attachment(let loaded):
            return { @concurrent in
                try AttachmentLoader.checkSize(of: loaded.attachment.fileURL, maximum: maximumFileSize)
                return loaded
            }
        }
    }

    private func finishLoading(_ id: Item.ID, _ result: Result<LoadedAttachment, any Error>, maximumFileSize: Int64?) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        switch result {
        case .success(let loaded):
            loads[id] = Load(file: loaded.file)
            items[index].kind = loaded.attachment.kind
            items[index].name = loaded.attachment.displayName ?? items[index].name
            items[index].state = .ready(loaded.attachment)
        case .failure(AttachmentLoadingError.tooLarge):
            let name = items[index].name
            remove(id: id)
            refuse {
                $0.maximumFileSize = maximumFileSize
                $0.oversizedItemCount += 1
                if let name { $0.oversizedNames.append(name) }
            }
        case .failure:
            loads[id]?.task = nil
            items[index].state = .failed
        }
    }

    private func discard(_ load: Load?) {
        load?.task?.cancel()
        load?.file?.delete()
    }
}

private extension ComposerAttachmentQueue.Source {
    var kind: ComposerAttachment.Kind {
        switch self {
        case .provider(let provider, _): ComposerAttachment.Kind(provider.composerFileType ?? .data)
        case .photo(let item): item.supportedContentTypes.contains { $0.conforms(to: .movie) } ? .video : .image
        case .file(let url): ComposerAttachment.Kind(UTType(filenameExtension: url.pathExtension) ?? .data)
        case .attachment(let loaded): loaded.attachment.kind
        }
    }

    var name: String? {
        switch self {
        case .provider(let provider, _): provider.suggestedName
        case .photo: nil
        case .file(let url): url.lastPathComponent
        case .attachment(let loaded): loaded.attachment.displayName
        }
    }

    var canRetry: Bool {
        switch self {
        case .provider(_, let canRetry): canRetry
        case .photo, .file, .attachment: true
        }
    }
}

extension ComposerAttachment {
    /// The file's name, or `nil` if it is only a unique identifier.
    var displayName: String? {
        let stem = fileURL.deletingPathExtension().lastPathComponent
        let identifier = stem.hasPrefix("attachment-") ? String(stem.dropFirst("attachment-".count)) : stem
        return UUID(uuidString: identifier) == nil ? fileURL.lastPathComponent : nil
    }
}

/// What a ``ComposerAttachmentQueue`` didn't add because of its limits.
public struct ComposerAttachmentRefusal: Error, Hashable, Sendable {
    /// How many items were too many.
    public var excessItemCount = 0
    /// The limit those items went over.
    public var maximumItemCount: Int?
    /// How many files were too large.
    public var oversizedItemCount = 0
    /// The names of the files that were too large, as far as they have one.
    public var oversizedNames: [String] = []
    /// The limit those files went over, in bytes.
    public var maximumFileSize: Int64?

    public init() {}
}
#endif
