#if canImport(UIKit)
import AVFoundation
import ImageIO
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
        let deadline = Date.now.addingTimeInterval(30)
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

    // MARK: - Metadata

    private func prepare(_ url: URL, _ type: UTType, removingLocation: Bool = true) async throws -> ComposerAttachment {
        try await AttachmentMetadata.prepare(LoadedAttachment(ComposerAttachment(fileURL: url, contentType: type)), removingLocation: removingLocation).keep()
    }

    private func source(_ url: URL) throws -> CGImageSource {
        try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    }

    private func properties(_ url: URL, at index: Int = 0) throws -> [CFString: Any] {
        try #require(CGImageSourceCopyPropertiesAtIndex(source(url), index, nil) as? [CFString: Any])
    }

    private func pixels(_ url: URL) throws -> Data {
        let image = try #require(CGImageSourceCreateImageAtIndex(source(url), 0, nil))
        return try #require(image.dataProvider?.data) as Data
    }

    @Test(arguments: [UTType.jpeg, .heic, .tiff, .png])
    func removesOnlyTheLocationOfImages(type: UTType) async throws {
        let original = try ImageFixture(type: type).data()
        let url = try temporaryFile("photo.\(type.preferredFilenameExtension!)", original)
        #expect(AttachmentMetadata.hasLocation(try source(url)))
        let before = try pixels(url)

        let attachment = try await prepare(url, type)
        let result = attachment.fileURL
        #expect(!AttachmentMetadata.hasLocation(try source(result)))
        #expect(try properties(result)[kCGImagePropertyGPSDictionary] == nil)
        #expect(try pixels(result) == before)
        #expect(try properties(result)[kCGImagePropertyOrientation] as? Int == 6)
        #expect(try properties(result)[kCGImagePropertyProfileName] as? String == "Display P3")
        let exif = try properties(result)[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifLensModel] as? String == "Lens")
        #expect(CGImageSourceGetType(try source(result)) as String? == type.identifier)

        #expect(result.lastPathComponent == url.lastPathComponent)
        #expect(attachment.contentType == type)
        // On its side: 64 × 32 pixels are shown as 32 × 64.
        #expect(attachment.pixelSize == CGSize(width: 32, height: 64))
        #expect(attachment.fileSize == Int64(try Data(contentsOf: result).count))
        #expect(attachment.duration == nil)
        // The copy with the location is gone.
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test(arguments: [UTType.gif, .png], [true, false])
    func animationsKeepTheirFrames(type: UTType, hasLocation: Bool) async throws {
        let url = try temporaryFile("animation.\(type.preferredFilenameExtension!)", ImageFixture(type: type, frames: 3, hasLocation: hasLocation).data())
        // Looked up in the file, as ImageIO on iOS 18 doesn't read the metadata of a GIF.
        func mentionsLocation(_ url: URL) throws -> Bool {
            try AttachmentMetadata.hasLocation(source(url)) || type == .gif && Data(contentsOf: url).range(of: Data("GPS".utf8)) != nil
        }
        #expect(try mentionsLocation(url) == hasLocation)
        let original = try Data(contentsOf: url)
        let result = try await prepare(url, type).fileURL
        #expect(CGImageSourceGetCount(try source(result)) == 3)
        #expect(try !mentionsLocation(result))
        for index in 0..<3 {
            let properties = try properties(result, at: index)
            let delay = (properties[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFUnclampedDelayTime]
                ?? (properties[kCGImagePropertyPNGDictionary] as? [CFString: Any])?[kCGImagePropertyAPNGUnclampedDelayTime]
            #expect(abs((delay as? Double ?? 0) - 0.2) < 0.001)
        }
        let global = CGImageSourceCopyProperties(try source(result), nil) as? [CFString: Any]
        let loops = (global?[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFLoopCount]
            ?? (global?[kCGImagePropertyPNGDictionary] as? [CFString: Any])?[kCGImagePropertyAPNGLoopCount]
        #expect(loops as? Int == 4)
        // Without a location there is nothing to rewrite.
        if !hasLocation { #expect(try Data(contentsOf: result) == original) }
    }

    @Test func gifLosesOnlyItsLocation() throws {
        let plain = try ImageFixture(type: .gif, frames: 3, hasLocation: false).data()
        let located = ImageFixture.addingXMPLocation(toGIF: plain)
        #expect(located.count > plain.count)
        #expect(AttachmentMetadata.gifWithoutLocation(located) == plain)
        #expect(AttachmentMetadata.gifWithoutLocation(plain) == nil)
        // A damaged file ends early.
        #expect(AttachmentMetadata.gifWithoutLocation(located.prefix(300)) != nil)
    }

    @Test func gainMapsSurvive() async throws {
        for type in [UTType.jpeg, .heic] {
            let url = try temporaryFile("hdr.\(type.preferredFilenameExtension!)", ImageFixture(type: type, hasGainMap: true).data())
            #expect(CGImageSourceCopyAuxiliaryDataInfoAtIndex(try source(url), 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil)
            let result = try source(try await prepare(url, type).fileURL)
            #expect(!AttachmentMetadata.hasLocation(result))
            #expect(CGImageSourceCopyAuxiliaryDataInfoAtIndex(result, 0, kCGImageAuxiliaryDataTypeHDRGainMap) != nil, "\(type)")
        }
    }

    @Test func imagesOfReadOnlyTypesAreConverted() async throws {
        let webP = try #require(UTType("org.webmproject.webp"))
        let url = try temporaryFile("sticker.webp", ImageFixture.webPWithLocation())
        #expect(AttachmentMetadata.hasLocation(try source(url)))
        let attachment = try await prepare(url, webP)
        #expect([.png, .jpeg].contains(attachment.contentType))
        #expect(attachment.fileURL.pathExtension == attachment.contentType.preferredFilenameExtension)
        #expect(!AttachmentMetadata.hasLocation(try source(attachment.fileURL)))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func locationStaysWhenAskedTo() async throws {
        let original = try ImageFixture(type: .jpeg).data()
        let url = try temporaryFile("photo.jpg", original)
        let attachment = try await prepare(url, .jpeg, removingLocation: false)
        #expect(attachment.fileURL == url)
        #expect(try Data(contentsOf: url) == original)
        #expect(attachment.pixelSize == CGSize(width: 32, height: 64))
    }

    @Test func unreadableImagesStayAsTheyAre() async throws {
        let url = try temporaryFile("drawing.svg", Data("<svg/>".utf8))
        let attachment = try await prepare(url, .svg)
        #expect(attachment.fileURL == url)
        #expect(attachment.pixelSize == nil)
        #expect(attachment.fileSize == 6)
    }

    @Test(arguments: [(AVFileType.mov, UTType.quickTimeMovie), (.mp4, .mpeg4Movie)])
    func removesTheLocationOfVideos(fileType: AVFileType, type: UTType) async throws {
        let url = try temporaryFile("clip.\(type.preferredFilenameExtension!)", Data())
        try await VideoFixture.write(to: url, fileType: fileType)
        #expect(await AttachmentMetadata.hasLocation(AVURLAsset(url: url)))

        let attachment = try await prepare(url, type)
        let asset = AVURLAsset(url: attachment.fileURL)
        #expect(await !AttachmentMetadata.hasLocation(asset))
        #expect(attachment.fileURL.lastPathComponent == url.lastPathComponent)
        // 160 × 96 pixels, turned by 90°.
        #expect(attachment.pixelSize == CGSize(width: 96, height: 160))
        #expect(abs((attachment.duration ?? 0) - 2) < 0.1)
        #expect(attachment.fileSize == AttachmentLoader.fileSize(of: attachment.fileURL))
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.formatDescriptions).first?.mediaSubType == .h264)
        #expect(try await track.load(.preferredTransform).b == 1)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func initialisersStayCompatible() {
        let url = URL(fileURLWithPath: "/tmp/a.png")
        let attachment = ComposerAttachment(kind: .image, fileURL: url, contentType: .png)
        #expect(attachment.pixelSize == nil && attachment.duration == nil && attachment.fileSize == nil)
        #expect(attachment == ComposerAttachment(fileURL: url, contentType: .png))
    }

    @Test func temporaryFilesDeleteOnlyWhatIsTemporary() throws {
        let caches = try #require(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        let outside = caches.appendingPathComponent("keep-\(UUID().uuidString).txt")
        try Data([1]).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }
        TemporaryFile(outside).delete()
        #expect(FileManager.default.fileExists(atPath: outside.path))
        // A path that only starts in the temporary directory.
        let detour = FileManager.default.temporaryDirectory.path + "/../Library/Caches/" + outside.lastPathComponent
        TemporaryFile(URL(fileURLWithPath: detour)).delete()
        #expect(FileManager.default.fileExists(atPath: outside.path))

        let inside = try temporaryFile("a.txt", Data([1]))
        do { _ = TemporaryFile(inside) }
        #expect(!FileManager.default.fileExists(atPath: inside.deletingLastPathComponent().path))
        let kept = try temporaryFile("b.txt", Data([1]))
        do { TemporaryFile(kept).keep() }
        #expect(FileManager.default.fileExists(atPath: kept.path))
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

// MARK: - Fixtures

/// A real image file: 64 × 32 pixels in Display P3, on its side, taken in Rome.
struct ImageFixture {
    var type: UTType
    var frames = 1
    var hasLocation = true
    var hasGainMap = false

    static var location: [CFString: Any] { [
        kCGImagePropertyGPSLatitude: 41.9, kCGImagePropertyGPSLatitudeRef: "N",
        kCGImagePropertyGPSLongitude: 12.5, kCGImagePropertyGPSLongitudeRef: "E",
    ] }

    func data() throws -> Data {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, frames, nil))
        if frames > 1 {
            CGImageDestinationSetProperties(destination, [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 4],
                kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 4],
            ] as CFDictionary)
        }
        for frame in 0..<frames {
            var properties: [CFString: Any] = [
                kCGImagePropertyOrientation: 6,
                kCGImagePropertyExifDictionary: [kCGImagePropertyExifLensModel: "Lens"],
            ]
            if hasLocation { properties[kCGImagePropertyGPSDictionary] = Self.location }
            if frames > 1 {
                properties[kCGImagePropertyGIFDictionary] = [kCGImagePropertyGIFDelayTime: 0.2]
                properties[kCGImagePropertyPNGDictionary] = [kCGImagePropertyAPNGDelayTime: 0.2]
            }
            let image = try Self.image(shade: CGFloat(frame) / CGFloat(frames))
            CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        }
        if hasGainMap {
            let description: [CFString: Any] = [
                kCGImagePropertyPixelFormat: kCVPixelFormatType_OneComponent8,
                kCGImagePropertyWidth: 32, kCGImagePropertyHeight: 16, kCGImagePropertyBytesPerRow: 32,
            ]
            let metadata = CGImageMetadataCreateMutable()
            CGImageMetadataRegisterNamespaceForPrefix(metadata, "http://ns.apple.com/HDRGainMap/1.0/" as CFString, "HDRGainMap" as CFString, nil)
            CGImageMetadataSetValueWithPath(metadata, nil, "HDRGainMap:HDRGainMapVersion" as CFString, 65536 as CFNumber)
            CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeHDRGainMap, [
                kCGImageAuxiliaryDataInfoData: Data(repeating: 99, count: 512),
                kCGImageAuxiliaryDataInfoDataDescription: description,
                kCGImageAuxiliaryDataInfoMetadata: metadata,
            ] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
        return type == .gif && hasLocation ? Self.addingXMPLocation(toGIF: data as Data) : data as Data
    }

    /// GIF has no EXIF, only XMP, which ImageIO on iOS 18 doesn't write. The block is put
    /// together by hand, after the header and the colours shared by all frames.
    static func addingXMPLocation(toGIF gif: Data) -> Data {
        let xmp = """
        <?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?><x:xmpmeta xmlns:x="adobe:ns:meta/">\
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">\
        <rdf:Description rdf:about="" xmlns:exif="http://ns.adobe.com/exif/1.0/">\
        <exif:GPSLatitude>41,54.0N</exif:GPSLatitude><exif:GPSLongitude>12,30.0E</exif:GPSLongitude>\
        </rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end="w"?>
        """
        let bytes = [UInt8](gif)
        let colors = bytes[10] & 0x80 == 0 ? 0 : 3 << (Int(bytes[10] & 0x07) + 1)
        let start = 13 + colors
        let end: [UInt8] = [0x01] + (0...255).reversed().map { UInt8($0) } + [0x00]
        return Data(bytes[..<start]) + Data([0x21, 0xFF, 0x0B]) + Data("XMP DataXMP".utf8) + Data(xmp.utf8) + Data(end) + Data(bytes[start...])
    }

    private static func image(shade: CGFloat) throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try #require(CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: shade, green: 0.4, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 32))
        return try #require(context.makeImage())
    }

    /// A WebP of one pixel with EXIF, put together by hand because ImageIO can't write the type.
    static func webPWithLocation() throws -> Data {
        // The contents of an EXIF chunk are laid out like a TIFF file.
        let exif = try ImageFixture(type: .tiff).data()
        let pixel = try #require(Data(base64Encoded: "UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA==")).dropFirst(12)
        func size(_ count: Int) -> Data { withUnsafeBytes(of: UInt32(count).littleEndian) { Data($0) } }
        func chunk(_ name: String, _ data: Data) -> Data {
            Data(name.utf8) + size(data.count) + data + Data(count: data.count % 2)
        }
        let body = Data("WEBP".utf8) + chunk("VP8X", Data([8, 0, 0, 0, 0, 0, 0, 0, 0, 0])) + pixel + chunk("EXIF", exif)
        return Data("RIFF".utf8) + size(body.count) + body
    }
}

/// A real video of two seconds: 160 × 96 pixels, turned by 90°, taken in Rome.
enum VideoFixture {
    static func write(to url: URL, fileType: AVFileType = .mov, hasLocation: Bool = true) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: fileType)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 96,
        ])
        input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 96, ty: 0)
        if hasLocation {
            writer.metadata = [AVMetadataIdentifier.commonIdentifierLocation, .quickTimeMetadataLocationISO6709, .quickTimeUserDataLocationISO6709].map {
                let item = AVMutableMetadataItem()
                item.identifier = $0
                item.value = "+41.9000+012.5000/" as NSString
                item.dataType = kCMMetadataBaseDataType_UTF8 as String
                return item
            }
        }
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 96,
        ])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<30 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &buffer)
            adaptor.append(try #require(buffer), withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 15))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
    }
}
#endif
