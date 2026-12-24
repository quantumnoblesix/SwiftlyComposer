#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import SwiftlyComposer

@MainActor
@Suite struct AttachmentTests {
    private static let png = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { $0.fill(CGRect(x: 0, y: 0, width: 2, height: 2)) }
    private static let pdf = Data("%PDF-1.4".utf8)
    private static let zip = Data([0x50, 0x4B, 0x03, 0x04])

    /// A provider with the given representations, in order.
    private func provider(_ types: (UTType, Data)..., name: String? = nil) -> NSItemProvider {
        let provider = NSItemProvider()
        for (type, data) in types {
            provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { completion in
                completion(data, nil)
                return nil
            }
        }
        provider.suggestedName = name
        return provider
    }

    private func temporaryFile(_ name: String, _ data: Data) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    // MARK: - Classification

    @Test func filesAreAttachments() throws {
        for type in [UTType.png, .heic, .gif, .svg, .image, .mpeg4Movie, .quickTimeMovie, .mp3, .mpeg4Audio, .pdf, .zip, .data] {
            #expect(provider((type, Data([1]))).isComposerAttachment, "\(type)")
        }
        let docx = try #require(UTType(filenameExtension: "docx"))
        #expect(provider((docx, Data([1]))).isComposerAttachment)
        #expect(NSItemProvider(object: UIImage(systemName: "star")!).isComposerAttachment)
        #expect(NSItemProvider(object: URL(fileURLWithPath: "/tmp/notes.txt") as NSURL).isComposerAttachment)
    }

    @Test func textAndLinksAreNotAttachments() {
        for type in [UTType.plainText, .utf8PlainText, .html, .rtf, .rtfd, .flatRTFD, .webArchive, .url] {
            #expect(!provider((type, Data([1]))).isComposerAttachment, "\(type)")
        }
        #expect(!NSItemProvider(object: "hello" as NSString).isComposerAttachment)
        #expect(!NSItemProvider(object: NSAttributedString(string: "hello")).isComposerAttachment)
        #expect(!NSItemProvider(object: URL(string: "https://example.org/a.zip")! as NSURL).isComposerAttachment)
        #expect(!NSItemProvider().isComposerAttachment)
    }

    @Test func otherRepresentationsDecideForData() {
        // An app's own data next to text is text; an image next to its link is an image.
        #expect(!provider((.data, Data([1])), (.utf8PlainText, Data("a".utf8))).isComposerAttachment)
        #expect(!provider((.zip, Data([1])), (.url, Data("https://example.org".utf8))).isComposerAttachment)
        #expect(provider((.url, Data("https://example.org".utf8)), (.png, Self.png)).isComposerAttachment)
    }

    @Test func dropTypesCoverEveryAttachment() throws {
        let docx = try #require(UTType(filenameExtension: "docx"))
        for type in [UTType.png, .quickTimeMovie, .mp3, .pdf, .fileURL, .zip, docx] {
            #expect(AttachmentLoader.dropTypes.contains { type.conforms(to: $0) }, "\(type)")
        }
    }

    // MARK: - Loading

    @Test func loadsInOrderAndSkipsTheRest() async throws {
        let attachments = await AttachmentLoader.load([
            provider((.zip, Self.zip), name: "archive"),
            provider((.utf8PlainText, Data("hello".utf8))),
            provider((.png, Self.png), name: "photo.png"),
            provider((.html, Data("<b>hello</b>".utf8))),
            NSItemProvider(object: URL(string: "https://example.org")! as NSURL),
            provider((.pdf, Self.pdf), name: "Report 1.2"),
        ])
        #expect(attachments.map(\.kind) == [.file, .image, .file])
        #expect(attachments.map(\.contentType) == [.zip, .png, .pdf])
        #expect(attachments.map(\.fileURL.lastPathComponent) == ["archive.zip", "photo.png", "Report 1.2.pdf"])
        #expect(try attachments.map { try Data(contentsOf: $0.fileURL) } == [Self.zip, Self.png, Self.pdf])
        #expect(attachments.allSatisfy { $0.fileURL.path.hasPrefix(FileManager.default.temporaryDirectory.path) })
    }

    @Test func slowProvidersKeepTheirPlace() async {
        let slow = NSItemProvider()
        slow.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { completion in
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { completion(Data([1]), nil) }
            return nil
        }
        let attachments = await AttachmentLoader.load([slow, provider((.pdf, Self.pdf))])
        #expect(attachments.map(\.contentType) == [.png, .pdf])
    }

    @Test func failedProvidersAreSkipped() async {
        let broken = NSItemProvider()
        broken.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { completion in
            completion(nil, CocoaError(.fileReadUnknown))
            return nil
        }
        let missing = NSItemProvider(object: URL(fileURLWithPath: "/nowhere/a.zip") as NSURL)
        let attachments = await AttachmentLoader.load([broken, missing, provider((.pdf, Self.pdf))])
        #expect(attachments.map(\.contentType) == [.pdf])
    }

    @Test func loadsFileURLs() async throws {
        let text = try temporaryFile("notes.txt", Data("hello".utf8))
        let image = try temporaryFile("photo.png", Self.png)
        let attachments = await AttachmentLoader.load([
            NSItemProvider(object: text as NSURL),
            try #require(NSItemProvider(contentsOf: image)),
        ])
        #expect(attachments.map(\.kind) == [.file, .image])
        // A provider made from a file's contents suggests no name, so the system names the copy.
        #expect(attachments.first?.fileURL.lastPathComponent == "notes.txt")
        #expect(attachments.last?.fileURL.pathExtension == "png")
        #expect(attachments.first?.contentType == .plainText)
        // The attachment is a copy: the original stays where it was.
        #expect(attachments.first?.fileURL != text)
        #expect(try attachments.first.map { try Data(contentsOf: $0.fileURL) } == Data("hello".utf8))
        #expect(FileManager.default.fileExists(atPath: text.path))
    }

    @Test func loadsUIImagesAsImageFiles() async throws {
        let image = try #require(UIImage(data: Self.png))
        let attachment = try #require(await AttachmentLoader.load([NSItemProvider(object: image)]).first)
        #expect(attachment.kind == .image)
        #expect(attachment.contentType.preferredFilenameExtension != nil)
        #expect(UIImage(contentsOfFile: attachment.fileURL.path) != nil)
    }

    @Test func loadingStartsRightAway() async {
        final class Flag: @unchecked Sendable { var isSet = false }
        let started = Flag()
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { completion in
            started.isSet = true
            completion(Data([1]), nil)
            return nil
        }
        let loading = AttachmentLoader.startLoading([provider])
        // Blocks the main actor, so only a load that has already started can set the flag.
        let deadline = Date.now.addingTimeInterval(2)
        while !started.isSet, Date.now < deadline { usleep(1000) }
        #expect(started.isSet)
        #expect(await loading.value.count == 1)
    }

    @Test func fileNamesFitTheirType() {
        #expect(AttachmentLoader.fileName("photo.HEIC", for: .heic) == "photo.HEIC")
        #expect(AttachmentLoader.fileName("photo.heic", for: .jpeg) == "photo.jpeg")
        #expect(AttachmentLoader.fileName("photo.jpg", for: .jpeg) == "photo.jpg")
        #expect(AttachmentLoader.fileName("v1.2", for: .pdf) == "v1.2.pdf")
        #expect(AttachmentLoader.fileName("backup.zip", for: .data, fallbackExtension: "dat") == "backup.zip")
        #expect(AttachmentLoader.fileName("../../a/b", for: .png) == "..-..-a-b.png")
        #expect(AttachmentLoader.fileName("..", for: .png) == "attachment.png")
    }

    // MARK: - Expand handle

    @Test func handleExpandsAndCollapsesPastTheThreshold() {
        let threshold = ComposerExpandHandle.threshold
        #expect(ComposerExpandHandle.isExpanded(after: -threshold, from: false))
        #expect(!ComposerExpandHandle.isExpanded(after: -threshold + 1, from: false))
        #expect(!ComposerExpandHandle.isExpanded(after: threshold * 3, from: false))
        #expect(!ComposerExpandHandle.isExpanded(after: threshold, from: true))
        #expect(ComposerExpandHandle.isExpanded(after: threshold - 1, from: true))
        #expect(ComposerExpandHandle.isExpanded(after: -threshold * 3, from: true))
        #expect(!ComposerExpandHandle.isExpanded(after: 0, from: false))
        #expect(ComposerExpandHandle.isExpanded(after: 0, from: true))
    }

    @Test func handleFillsTheWidthAndIsTallEnoughToTouch() {
        let handle = ComposerExpandHandle(isExpanded: .constant(false), drag: .constant(0), color: .gray, expandLabel: "Expand", collapseLabel: "Collapse")
        let size = UIHostingController(rootView: handle).sizeThatFits(in: CGSize(width: 300, height: 1000))
        #expect(size.width == 300)
        #expect(size.height >= 20)
    }
}
#endif
