#if canImport(UIKit)
import ImageIO
import PhotosUI
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import SwiftlyComposer

@MainActor
@Suite struct AttachmentTrayTests {
    private static let pdf = Data("%PDF-1.4".utf8)

    /// A file outside the temporary directory, so that only copies are found there.
    private func original(_ name: String, _ data: Data = pdf) throws -> URL {
        let caches = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        let directory = caches.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    /// A file in the temporary directory, like the camera's.
    private func temporary(_ name: String, _ data: Data = pdf) throws -> URL {
        let url = try AttachmentLoader.newTemporaryURL(named: name)
        try data.write(to: url)
        return url
    }

    /// The files in the temporary directory whose name contains `name`.
    private func copies(of name: String) -> [String] {
        let files = FileManager.default.enumerator(atPath: FileManager.default.temporaryDirectory.path)
        return (files?.allObjects as? [String] ?? []).filter { $0.contains(name) }
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func wait(_ comment: Comment? = nil, until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(condition(), comment)
    }

    /// A provider that answers when told to.
    private final class SlowSource: @unchecked Sendable {
        private let lock = NSLock()
        private var completions: [@Sendable (Data?, (any Error)?) -> Void] = []
        private var requests = 0
        var requestCount: Int { lock.withLock { requests } }

        func provider(_ type: UTType = .pdf, name: String) -> NSItemProvider {
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { completion in
                self.lock.withLock {
                    self.completions.append(completion)
                    self.requests += 1
                }
                return nil
            }
            provider.suggestedName = name
            return provider
        }

        func finish(_ data: Data?) {
            let waiting = lock.withLock {
                defer { completions = [] }
                return completions
            }
            waiting.forEach { $0(data, data == nil ? CocoaError(.fileReadUnknown) : nil) }
        }
    }

    // MARK: - Loading

    @Test func placeholdersAppearAtOnceAndKeepTheirOrder() async throws {
        let queue = ComposerAttachmentQueue()
        let slow = SlowSource()
        queue.add(providers: [
            slow.provider(name: "slow"),
            NSItemProvider(object: "text" as NSString),
            NSItemProvider(object: try original("quick.txt") as NSURL),
        ])
        queue.add(files: [try original("last.pdf")])
        #expect(queue.items.map(\.name) == ["slow", nil, "last.pdf"] || queue.items.map(\.name) == ["slow", "quick.txt", "last.pdf"])
        #expect(queue.items.allSatisfy { $0.state == .loading })
        #expect(queue.isLoading && !queue.isEmpty && !queue.hasFailures)
        let ids = queue.items.map(\.id)

        try await wait { queue.readyAttachments.count == 2 }
        #expect(queue.items.first?.state == .loading)
        #expect(queue.isLoading)
        slow.finish(Self.pdf)
        try await wait { !queue.isLoading }
        #expect(queue.items.map(\.id) == ids)
        #expect(queue.items.map(\.name) == ["slow.pdf", "quick.txt", "last.pdf"])
        #expect(queue.readyAttachments.map(\.fileURL.lastPathComponent) == ["slow.pdf", "quick.txt", "last.pdf"])
        #expect(queue.readyAttachments.first?.fileSize == Int64(Self.pdf.count))
        queue.removeAll()
    }

    @Test func providersAreAskedBeforeAddReturns() {
        let queue = ComposerAttachmentQueue()
        let source = SlowSource()
        queue.add(providers: [source.provider(name: "a"), source.provider(name: "b")])
        // Blocks the main actor, so only loads that have already started can count.
        let deadline = Date.now.addingTimeInterval(2)
        while source.requestCount < 2, Date.now < deadline { usleep(1000) }
        #expect(source.requestCount == 2)
    }

    @Test func finishedAttachmentsGetTheirMetadata() async throws {
        let queue = ComposerAttachmentQueue()
        let url = try temporary("camera.jpg", ImageFixture(type: .jpeg).data())
        queue.add(ComposerAttachment(kind: .image, fileURL: url, contentType: .jpeg))
        try await wait { !queue.isLoading }
        let attachment = try #require(queue.readyAttachments.first)
        #expect(attachment.pixelSize == CGSize(width: 32, height: 64))
        #expect(!AttachmentMetadata.hasLocation(try #require(CGImageSourceCreateWithURL(attachment.fileURL as CFURL, nil))))
        // The version with the location is gone.
        #expect(!exists(url))
        queue.removeAll()
        #expect(!exists(attachment.fileURL))
    }

    @Test func locationStaysWhenTheAppWantsIt() async throws {
        let queue = ComposerAttachmentQueue(removesLocation: false)
        let photo = try original("rome.jpg", ImageFixture(type: .jpeg).data())
        queue.add(files: [photo])
        try await wait { !queue.isLoading }
        let copy = try #require(queue.readyAttachments.first).fileURL
        #expect(try Data(contentsOf: copy) == Data(contentsOf: photo))
        queue.removeAll()
    }

    // MARK: - Failure and retry

    @Test func failedFilesCanBeRetried() async throws {
        let queue = ComposerAttachmentQueue()
        let url = try original("late.pdf")
        try FileManager.default.removeItem(at: url)
        queue.add(files: [url, try original("fine.pdf")])
        try await wait { !queue.isLoading }
        #expect(queue.hasFailures)
        #expect(queue.items.map { $0.state == .failed } == [true, false])
        let id = try #require(queue.items.first).id

        queue.retry(id: id)
        #expect(queue.items.first?.state == .loading)
        try await wait { !queue.isLoading }
        #expect(queue.hasFailures)

        try Self.pdf.write(to: url)
        queue.retry(id: id)
        try await wait { !queue.isLoading }
        #expect(!queue.hasFailures)
        #expect(queue.readyAttachments.map(\.fileURL.lastPathComponent) == ["late.pdf", "fine.pdf"])
        #expect(queue.items.first?.id == id)
        queue.removeAll()
    }

    @Test(arguments: [true, false]) func providersAreRetriedOnlyWhenAllowed(canRetry: Bool) async throws {
        let queue = ComposerAttachmentQueue()
        let source = SlowSource()
        queue.add(providers: [source.provider(name: "report")], canRetry: canRetry)
        try await wait { source.requestCount == 1 }
        source.finish(nil)
        try await wait { queue.hasFailures }
        let item = try #require(queue.items.first)
        #expect(item.canRetry == canRetry)
        queue.retry(id: item.id)
        #expect(queue.isLoading == canRetry)
        if canRetry {
            try await wait { source.requestCount == 2 }
            source.finish(Self.pdf)
            try await wait { !queue.isLoading }
            #expect(queue.readyAttachments.count == 1)
        }
        queue.removeAll()
    }

    @Test func photosThatCannotBeLoadedFail() async throws {
        let queue = ComposerAttachmentQueue()
        queue.add(photos: [PhotosPickerItem(itemIdentifier: "missing")])
        #expect(queue.items.map(\.kind) == [.image])
        #expect(queue.items.first?.name == nil)
        try await wait { !queue.isLoading }
        #expect(queue.items.map(\.state) == [.failed])
        #expect(queue.items.first?.canRetry == true)
    }

    // MARK: - Removing and moving

    @Test func removingDeletesTheCopyAndNotTheOriginal() async throws {
        let queue = ComposerAttachmentQueue()
        let first = try original("first.pdf"), second = try original("second.pdf")
        queue.add(files: [first, second])
        try await wait { !queue.isLoading }
        let files = queue.readyAttachments.map(\.fileURL)
        queue.remove(id: queue.items[0].id)
        #expect(files.map(exists) == [false, true])
        #expect(!exists(files[0].deletingLastPathComponent()))
        #expect(queue.items.map(\.name) == ["second.pdf"])
        queue.removeAll()
        #expect(files.map(exists) == [false, false])
        #expect(queue.isEmpty)
        #expect(exists(first) && exists(second))
    }

    @Test func removingWhileAProviderLoadsLeavesNoFile() async throws {
        let queue = ComposerAttachmentQueue()
        let name = "removed-\(UUID().uuidString)"
        let source = SlowSource()
        queue.add(providers: [source.provider(name: name)])
        try await wait { source.requestCount == 1 }
        queue.remove(id: queue.items[0].id)
        #expect(queue.isEmpty)
        source.finish(Self.pdf)
        try await Task.sleep(for: .milliseconds(300))
        // The copy may still be on its way through a busy main actor, but not for long.
        try await wait("\(copies(of: name))") { copies(of: name).isEmpty }
        #expect(queue.isEmpty)
        #expect(copies(of: name).isEmpty, "\(copies(of: name))")
    }

    /// Removes at different moments: while copying, removing the location or reading the size.
    @Test func removingAtAnyMomentLeavesNoFile() async throws {
        let queue = ComposerAttachmentQueue()
        let name = "race-\(UUID().uuidString)"
        let photo = try original("\(name).heic", ImageFixture(type: .heic).data())
        for step in 0..<40 {
            queue.add(files: [photo])
            queue.add(providers: [try #require(NSItemProvider(contentsOf: photo))])
            queue.items.last.map { #expect($0.state == .loading) }
            try await Task.sleep(for: .microseconds(step * 500))
            queue.items.map(\.id).forEach(queue.remove)
        }
        try await wait("\(copies(of: name))") { copies(of: name).isEmpty }
        try await Task.sleep(for: .milliseconds(200))
        #expect(copies(of: name).isEmpty)
        #expect(exists(photo))
    }

    @Test func theQueueTakesItsFilesWithIt() async throws {
        var queue: ComposerAttachmentQueue? = ComposerAttachmentQueue()
        queue?.add(files: [try original("ready.pdf")])
        try await wait { queue?.isLoading == false }
        let file = try #require(queue?.readyAttachments.first).fileURL
        #expect(exists(file))
        let name = "gone-\(UUID().uuidString)"
        queue?.add(files: [try original("\(name).pdf")])
        queue = nil
        try await wait { !exists(file) && copies(of: name).isEmpty }
    }

    @Test func movesItems() throws {
        let queue = ComposerAttachmentQueue()
        queue.add(files: [try original("a.pdf"), try original("b.pdf"), try original("c.pdf")])
        let a = queue.items[0].id
        queue.move(id: a, to: 1)
        #expect(queue.items.map(\.name) == ["b.pdf", "a.pdf", "c.pdf"])
        queue.move(id: a, to: 99)
        #expect(queue.items.map(\.name) == ["b.pdf", "c.pdf", "a.pdf"])
        queue.move(id: a, to: -1)
        #expect(queue.items.map(\.name) == ["a.pdf", "b.pdf", "c.pdf"])
        queue.removeAll()
    }

    // MARK: - Sending

    @Test func takenFilesAreNeverDeleted() async throws {
        var queue: ComposerAttachmentQueue? = ComposerAttachmentQueue()
        let missing = try original("missing.pdf")
        try FileManager.default.removeItem(at: missing)
        queue?.add(files: [try original("a.pdf"), missing, try original("b.pdf")])
        try await wait { queue?.isLoading == false }
        let taken = try #require(queue?.takeReadyAttachments())
        #expect(taken.map(\.fileURL.lastPathComponent) == ["a.pdf", "b.pdf"])
        // What failed stays, for the user to retry or remove.
        #expect(queue?.items.map(\.name) == ["missing.pdf"])
        queue?.removeAll()
        queue = nil
        try await Task.sleep(for: .milliseconds(50))
        #expect(taken.allSatisfy { exists($0.fileURL) })

        // A failed upload can go back into a queue, which owns the files again.
        let next = ComposerAttachmentQueue()
        taken.forEach(next.add)
        try await wait { !next.isLoading }
        #expect(next.readyAttachments == taken)
        next.removeAll()
        #expect(taken.allSatisfy { !exists($0.fileURL) })
    }

    // MARK: - Limits

    @Test func refusesTooManyItems() async throws {
        let queue = ComposerAttachmentQueue(maximumItemCount: 2)
        #expect(queue.remainingItemCount == 2)
        queue.add(files: [try original("a.pdf"), try original("b.pdf"), try original("c.pdf")])
        #expect(queue.items.map(\.name) == ["a.pdf", "b.pdf"])
        #expect(queue.remainingItemCount == 0)
        var expected = ComposerAttachmentRefusal()
        expected.excessItemCount = 1
        expected.maximumItemCount = 2
        #expect(queue.refusal == expected)

        // A refused attachment's file goes too.
        let camera = try temporary("camera.pdf")
        queue.add(ComposerAttachment(kind: .file, fileURL: camera, contentType: .pdf))
        #expect(!exists(camera))
        #expect(queue.items.count == 2)

        queue.remove(id: queue.items[0].id)
        queue.add(files: [try original("d.pdf")])
        #expect(queue.refusal == nil)
        #expect(queue.items.map(\.name) == ["b.pdf", "d.pdf"])
        queue.removeAll()
    }

    @Test func refusesLargeFilesFromEverySource() async throws {
        let queue = ComposerAttachmentQueue(maximumFileSize: 100)
        let name = "large-\(UUID().uuidString)"
        let large = Data(count: 101)
        let camera = try temporary("\(name)-camera.pdf", large)
        let source = SlowSource()
        queue.add(files: [try original("\(name)-file.pdf", large), try original("small.pdf", Data(count: 100))])
        try await wait { !queue.isLoading }
        #expect(queue.items.map(\.name) == ["small.pdf"])
        #expect(queue.refusal?.oversizedNames == ["\(name)-file.pdf"])
        #expect(queue.refusal?.maximumFileSize == 100)

        queue.add(providers: [source.provider(name: "\(name)-drop")])
        #expect(queue.refusal == nil)
        try await wait { source.requestCount == 1 }
        source.finish(large)
        try await wait { !queue.isLoading }
        #expect(queue.refusal?.oversizedNames == ["\(name)-drop"])

        queue.add(ComposerAttachment(kind: .file, fileURL: camera, contentType: .pdf))
        try await wait { !queue.isLoading }
        #expect(queue.refusal?.oversizedItemCount == 1)
        #expect(queue.items.map(\.name) == ["small.pdf"])
        try await wait("\(copies(of: name))") { copies(of: name).isEmpty }
        queue.removeAll()
    }

    @Test func packagesCountAllTheirFiles() throws {
        let package = try original("inner.bin", Data(count: 60)).deletingLastPathComponent()
        try Data(count: 50).write(to: package.appendingPathComponent("other.bin"))
        #expect(AttachmentLoader.fileSize(of: package) == 110)
        #expect(throws: AttachmentLoadingError.tooLarge) { try AttachmentLoader.load(package, maximumFileSize: 100) }
    }

    // MARK: - Words

    @Test func refusalsReadWell() {
        let strings = ComposerAttachmentStrings()
        var refusal = ComposerAttachmentRefusal()
        #expect(strings.message(for: refusal).isEmpty)
        refusal.excessItemCount = 3
        refusal.maximumItemCount = 10
        #expect(strings.message(for: refusal) == "You can attach up to 10 items.")
        refusal.oversizedItemCount = 1
        refusal.maximumFileSize = 5_000_000
        let size = Int64(5_000_000).formatted(.byteCount(style: .file))
        #expect(strings.message(for: refusal) == "You can attach up to 10 items. One item is larger than \(size).")
        refusal.excessItemCount = 0
        refusal.oversizedNames = ["100%@.pdf"]
        #expect(strings.message(for: refusal) == "“100%@.pdf” is larger than \(size).")
        refusal.oversizedItemCount = 2
        #expect(strings.message(for: refusal) == "2 items are larger than \(size).")
    }

    @Test func voiceOverReadsTypeNameStateAndPosition() {
        let strings = ComposerAttachmentStrings()
        let url = URL(fileURLWithPath: "/tmp/clip.mov")
        var item = ComposerAttachmentQueue.Item(id: UUID(), state: .loading, kind: .video, name: "clip.mov", canRetry: true)
        #expect(AttachmentDescription.label(for: item, strings: strings) == "Video, clip.mov")
        #expect(AttachmentDescription.value(for: item, position: "1 of 3", strings: strings) == "Loading, 1 of 3")
        item.state = .failed
        #expect(AttachmentDescription.value(for: item, position: "1 of 3", strings: strings) == "Couldn't load, 1 of 3")
        item.state = .ready(ComposerAttachment(kind: .video, fileURL: url, contentType: .quickTimeMovie, duration: 7.2))
        let value = AttachmentDescription.value(for: item, position: "1 of 3", strings: strings)
        #expect(value.hasPrefix("Ready, 7 ") && value.hasSuffix(", 1 of 3"))
        item.kind = .image
        item.name = nil
        #expect(AttachmentDescription.label(for: item, strings: strings) == "Photo")
    }

    @Test func uniqueNamesAreNotShown() {
        func name(_ file: String) -> String? {
            ComposerAttachment(fileURL: URL(fileURLWithPath: "/tmp/\(file)"), contentType: .jpeg).displayName
        }
        #expect(name("attachment-\(UUID().uuidString).jpeg") == nil)
        #expect(name("\(UUID().uuidString).mov") == nil)
        #expect(name("attachment-1.pdf") == "attachment-1.pdf")
    }

    @Test func durationsReadLikeAClock() {
        #expect(AttachmentDescription.duration(7.4) == "0:07")
        #expect(AttachmentDescription.duration(59.6) == "1:00")
        #expect(AttachmentDescription.duration(3723) == "1:02:03")
    }

    // MARK: - Tray

    @Test func thumbnailsHaveTheDisplaySize() async throws {
        #expect(AttachmentThumbnailMaker.longSide(covering: 100, pixelSize: CGSize(width: 300, height: 200)) == 150)
        #expect(AttachmentThumbnailMaker.longSide(covering: 100, pixelSize: CGSize(width: 9000, height: 100)) == 400)
        #expect(AttachmentThumbnailMaker.longSide(covering: 100, pixelSize: nil) == 200)

        let photo = try original("photo.jpg", ImageFixture(type: .jpeg).data())
        let image = ComposerAttachment(kind: .image, fileURL: photo, contentType: .jpeg, pixelSize: CGSize(width: 32, height: 64))
        let thumbnail = try #require(await AttachmentThumbnailMaker.thumbnail(of: image, side: 10))
        #expect(thumbnail.width == 10 && thumbnail.height == 20)

        let clip = try original("clip.mov")
        try await VideoFixture.write(to: clip)
        let video = ComposerAttachment(kind: .video, fileURL: clip, contentType: .quickTimeMovie, pixelSize: CGSize(width: 96, height: 160))
        let frame = try #require(await AttachmentThumbnailMaker.thumbnail(of: video, side: 48))
        #expect(frame.height <= 80 && frame.height > frame.width)

        let broken = ComposerAttachment(kind: .image, fileURL: try original("broken.png"), contentType: .png)
        #expect(await AttachmentThumbnailMaker.thumbnail(of: broken, side: 10) == nil)
    }

    @Test func theTrayTakesNoSpaceWhileEmpty() throws {
        let queue = ComposerAttachmentQueue()
        func height(_ size: DynamicTypeSize) -> CGFloat {
            let tray = ComposerAttachmentTray(queue: queue, theme: .standard).dynamicTypeSize(size)
            return UIHostingController(rootView: tray).sizeThatFits(in: CGSize(width: 390, height: 1000)).height
        }
        #expect(height(.large) == 0)
        queue.add(files: [try original("a.pdf")])
        #expect(height(.large) == 76)
        #expect(height(.accessibility5) == 128)
        queue.removeAll()
        #expect(height(.large) == 0)
    }
}
#endif
