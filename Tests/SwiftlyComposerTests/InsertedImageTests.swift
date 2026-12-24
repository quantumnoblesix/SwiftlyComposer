#if canImport(UIKit)
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import SwiftlyComposer

@MainActor
@Suite(.serialized) struct InsertedImageTests {
    private static let png = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { $0.fill(CGRect(x: 0, y: 0, width: 2, height: 2)) }

    private var sticker: NSTextAttachment {
        let attachment = NSTextAttachment(data: Self.png, ofType: UTType.png.identifier)
        attachment.accessibilityLabel = "A cat"
        return attachment
    }

    private func expectClean(_ composer: ComposerViewModel, _ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(composer.textView.text == text, sourceLocation: sourceLocation)
        #expect(composer.isPlainTextMode || composer.model.plainText == text, sourceLocation: sourceLocation)
        #expect(composer.isEmpty == text.isEmpty, sourceLocation: sourceLocation)
        if !composer.isPlainTextMode { expectInSync(composer, sourceLocation: sourceLocation) }
    }

    private func makeReceiving(plainText: Bool = false) -> (ComposerViewModel, () -> [ComposerInsertedImage]) {
        final class Received { var images: [ComposerInsertedImage] = [] }
        let received = Received()
        let composer = makeComposer()
        composer.isPlainTextMode = plainText
        composer.textView.insertedImageHandler = { received.images.append($0) }
        return (composer, { received.images })
    }

    @Test func genmojiAreOfferedOnlyWithAHandler() {
        let textView = makeComposer().textView
        #expect(!textView.supportsAdaptiveImageGlyph)
        textView.insertedImageHandler = { _ in }
        #expect(textView.supportsAdaptiveImageGlyph)
        textView.insertedImageHandler = nil
        #expect(!textView.supportsAdaptiveImageGlyph)
    }

    @Test func genmojiOverrideIsTheOneUIKitCalls() {
        let selector = #selector(ComposerTextView.insert(_:replacementRange:))
        #expect(NSStringFromSelector(selector) == "insertAdaptiveImageGlyph:replacementRange:")
    }

    // MARK: Attributed text

    @Test(arguments: [false, true])
    func stickersInAttributedTextAreHandedOver(plainText: Bool) {
        let (composer, images) = makeReceiving(plainText: plainText)
        composer.textView.insertText("hi")
        let text = NSMutableAttributedString(string: " a")
        text.append(NSAttributedString(attachment: sticker))
        text.append(NSAttributedString(string: "b"))
        composer.textView.insertAttributedText(text)
        expectClean(composer, "hi ab")
        #expect(images().map(\.data) == [Self.png])
        #expect(images().first?.contentType == .png)
        #expect(images().first?.description == "A cat")
    }

    @Test func aStickerAloneLeavesTheTextAlone() throws {
        let (composer, images) = makeReceiving()
        composer.textView.insertAttributedText(NSAttributedString(attachment: sticker))
        expectClean(composer, "")
        composer.textView.insertText("word")
        let range = try #require(composer.textView.textRange(from: composer.textView.beginningOfDocument, to: composer.textView.endOfDocument))
        composer.textView.replace(range, withAttributedText: NSAttributedString(attachment: sticker))
        expectClean(composer, "")
        #expect(images().count == 2)
    }

    @Test func stickersAreDroppedWithoutAHandler() throws {
        let composer = makeComposer()
        composer.textView.insertText("word")
        composer.textView.insertAttributedText(NSAttributedString(attachment: sticker))
        expectClean(composer, "word")
        let range = try #require(composer.textView.textRange(from: composer.textView.beginningOfDocument, to: composer.textView.endOfDocument))
        composer.textView.replace(range, withAttributedText: NSAttributedString(attachment: sticker))
        expectClean(composer, "word")
    }

    @Test(arguments: [false, true])
    func placeholdersInTextAreDropped(plainText: Bool) {
        let composer = makeComposer()
        composer.isPlainTextMode = plainText
        composer.textView.insertText("\u{FFFC}")
        expectClean(composer, "")
        composer.textView.insertText("a\u{FFFC}b")
        expectClean(composer, "ab")
    }

    /// Input that changes the text storage without going through the overrides.
    @Test(arguments: [false, true])
    func imagesAlreadyInTheTextAreTakenOut(plainText: Bool) {
        let (composer, images) = makeReceiving(plainText: plainText)
        let textView = composer.textView
        textView.insertText("ab")
        textView.textStorage.insert(NSAttributedString(attachment: sticker), at: 1)
        textView.selectedRange = NSRange(location: 2, length: 0)
        composer.sync.textViewDidChange(textView)
        expectClean(composer, "ab")
        #expect(textView.selectedRange == NSRange(location: 1, length: 0))
        #expect(images().count == 1)
        textView.insertText("x")
        expectClean(composer, "axb")
    }

    @Test func mentionsAreNotImages() {
        let (composer, images) = makeReceiving()
        composer.setContent(markdown: "[Alice](https://matrix.to/#/@alice:x.org)")
        composer.textView.insertText(" ")
        composer.textView.textStorage.append(NSAttributedString(attachment: sticker))
        composer.textView.selectedRange = NSRange(location: 3, length: 0)
        composer.sync.textViewDidChange(composer.textView)
        composer.textView.insertText("x")
        #expect(composer.model.plainText == "Alice x")
        #expect(composer.mentionsState.userIDs == ["@alice:x.org"])
        #expect(images().count == 1)
        expectInSync(composer)
    }

    @Test func imagesWaitForComposedText() {
        let (composer, images) = makeReceiving()
        composer.textView.textStorage.append(NSAttributedString(attachment: sticker))
        composer.textView.selectedRange = NSRange(location: 1, length: 0)
        composer.textView.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        #expect(images().isEmpty)
        composer.textView.unmarkText()
        expectClean(composer, "か")
        #expect(images().count == 1)
    }

    @Test func attachmentsWithoutDataAreRendered() {
        let image = UIImage(data: Self.png)!
        #expect(ComposerInsertedImage(NSTextAttachment(image: image))?.contentType == .png)
        #expect(ComposerInsertedImage(NSTextAttachment()) == nil)
        #expect(ComposerInsertedImage(NSTextAttachment(data: Data("%PDF".utf8), ofType: UTType.pdf.identifier)) == nil)
    }

    // MARK: Paste and drop

    private func provider(_ type: UTType, _ data: Data) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { completion in
            completion(data, nil)
            return nil
        }
        provider.suggestedName = "cat"
        return provider
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
    }

    @Test func pastedStickersReachTheHandler() async throws {
        let (composer, images) = makeReceiving()
        let providers = [provider(.png, Self.png)]
        #expect(composer.textView.canPaste(providers))
        composer.textView.paste(itemProviders: providers)
        try await wait { !images().isEmpty }
        #expect(images().map(\.data) == [Self.png])
        #expect(images().first?.description == "cat")
        expectClean(composer, "")
    }

    @Test func thePasteHandlerComesFirst() {
        let (composer, images) = makeReceiving()
        var pasted = 0
        composer.textView.pasteHandler = { pasted += $0.count }
        composer.textView.paste(itemProviders: [provider(.png, Self.png)])
        #expect(pasted == 1)
        #expect(images().isEmpty)
    }

    @Test func imagesAreRefusedWithoutAHandler() async throws {
        let composer = makeComposer()
        let providers = [provider(.png, Self.png)]
        #expect(!composer.textView.canPaste(providers))
        composer.textView.paste(itemProviders: providers)
        try await Task.sleep(for: .milliseconds(200))
        expectClean(composer, "")
        #expect(composer.textView.canPaste([NSItemProvider(object: "text" as NSString)]))
    }

    // MARK: Genmoji

    @Test func genmojiAreHandedOver() throws {
        let glyph = NSAdaptiveImageGlyph(imageContent: try #require(Self.glyphData()))
        let (composer, images) = makeReceiving()
        composer.textView.insertText("a cat")
        let textView = composer.textView
        let start = try #require(textView.position(from: textView.beginningOfDocument, offset: 2))
        let range = try #require(textView.textRange(from: start, to: textView.endOfDocument))
        textView.insert(glyph, replacementRange: range)
        expectClean(composer, "a ")
        #expect(images().map(\.data) == [glyph.imageContent])
        #expect(images().first?.contentType == NSAdaptiveImageGlyph.contentType)
        #expect(images().first?.description == "A cat")

        // One that UIKit put in the text itself.
        textView.textStorage.append(NSAttributedString(adaptiveImageGlyph: glyph, attributes: [:]))
        textView.selectedRange = NSRange(location: 3, length: 0)
        composer.sync.textViewDidChange(textView)
        expectClean(composer, "a ")
        #expect(images().count == 2)

        textView.insertedImageHandler = nil
        textView.insert(glyph, replacementRange: try #require(textView.selectedTextRange))
        expectClean(composer, "a ")
    }

    /// An image in the format of adaptive glyphs: several sizes, with the identifier and the
    /// description in the metadata. The real ones come from the keyboard.
    private static func glyphData() -> Data? {
        let data = NSMutableData()
        let sizes = [40, 64, 96, 160, 320]
        guard let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, sizes.count, nil) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let metadata = [kCGImagePropertyTIFFDictionary: [
            kCGImagePropertyTIFFDocumentName: "composer-test-cat",
            kCGImagePropertyTIFFImageDescription: "A cat",
        ]] as CFDictionary
        for size in sizes {
            let bounds = CGRect(x: 0, y: 0, width: size, height: size)
            let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { $0.fill(bounds) }
            guard let image = image.cgImage else { return nil }
            CGImageDestinationAddImage(destination, image, metadata)
        }
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
#endif
