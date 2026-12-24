#if canImport(UIKit)
import Testing
import UIKit
@testable import SwiftlyComposer

@MainActor
@Suite(.serialized) struct CustomEmojiWiringTests {
    private let party = CustomEmoji(shortcode: "party", url: "mxc://a/b")

    @Test func imageThatLoadsLaterReplacesTheShortcode() throws {
        let composer = makeComposer()
        var image: UIImage?
        var refresh: (@MainActor () -> Void)?
        composer.customEmojiRenderer = ImageCustomEmojiRenderer { _, reload in
            refresh = reload
            return image
        }
        composer.textView.insertText("a :pa")
        composer.insertCustomEmoji(party, replacing: composer.suggestion)
        composer.textView.insertText("z")
        func attachment() -> NSTextAttachment? {
            composer.textView.textStorage.attribute(.attachment, at: 2, effectiveRange: nil) as? NSTextAttachment
        }
        let placeholder = try #require(attachment())

        image = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).image { $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) }
        // Not while an input method is composing.
        composer.textView.setMarkedText("k", selectedRange: NSRange(location: 1, length: 0))
        let reload = try #require(refresh)
        reload()
        #expect(composer.textView.markedTextRange != nil)
        #expect(attachment() === placeholder)
        composer.textView.unmarkText()
        #expect(attachment() !== placeholder)
        #expect(composer.model.markdown.hasSuffix(" zk"))
        expectInSync(composer)
    }

    @Test func suggestionRowInsertsTheEmoji() throws {
        let composer = makeComposer()
        composer.textView.insertText(":pa")
        composer.completeSuggestion(with: .customEmoji(party))
        #expect(composer.model.plainText == ":party: ")
        #expect(composer.model.html.contains("data-mx-emoticon"))
        expectInSync(composer)
    }
}
#endif
