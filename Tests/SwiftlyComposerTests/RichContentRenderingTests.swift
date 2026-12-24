#if canImport(UIKit)
import Testing
import UIKit
@testable import SwiftlyComposer

/// Spoilers, headings and custom emoji in the field.
@MainActor
@Suite(.serialized) struct RichContentRenderingTests {
    private let party = CustomEmoji(shortcode: "party", url: "mxc://x.org/party", title: "Party parrot")

    private func attribute<Value>(_ key: NSAttributedString.Key, at index: Int, in composer: ComposerViewModel) -> Value? {
        composer.textView.textStorage.attribute(key, at: index, effectiveRange: nil) as? Value
    }

    private func pointSize(at index: Int, in composer: ComposerViewModel) -> CGFloat? {
        let font: UIFont? = attribute(.font, at: index, in: composer)
        return font?.pointSize
    }

    private func renderer(
        image: @escaping ImageCustomEmojiRenderer.ImageProvider = { _, _ in nil },
        cache: MentionAttachmentCache = MentionAttachmentCache()
    ) -> ComposerRenderer {
        ComposerRenderer(
            style: .standard,
            mentionRenderer: PillMentionRenderer(),
            traitCollection: .current,
            attachmentCache: cache,
            customEmojiRenderer: ImageCustomEmojiRenderer(image: image)
        )
    }

    private func square(_ side: CGFloat, width: CGFloat? = nil) -> UIImage {
        let size = CGSize(width: width ?? side, height: side)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor.systemPink.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    // MARK: Spoilers

    @Test func spoilerHasABackgroundAndKeepsItsText() {
        let composer = makeComposer()
        composer.setContent(html: "a <span data-mx-spoiler>b <strong>c</strong></span>")
        let plain: UIColor? = attribute(.backgroundColor, at: 0, in: composer)
        let hidden: UIColor? = attribute(.backgroundColor, at: 2, in: composer)
        let bold: UIColor? = attribute(.backgroundColor, at: 4, in: composer)
        #expect(plain == nil)
        #expect(hidden == composer.style.spoilerBackground)
        #expect(bold == composer.style.spoilerBackground)
        let color: UIColor? = attribute(.foregroundColor, at: 2, in: composer)
        #expect(color == composer.style.textColor)
        #expect(composer.textView.text == "a b c")
        expectInSync(composer)
    }

    @Test func spoilerToggledAtTheCursorMarksTypedText() {
        let composer = makeComposer()
        composer.textView.insertText("a")
        composer.apply(.spoiler)
        #expect(composer.actionStates[.spoiler] == .reversed)
        composer.textView.insertText("b")
        #expect(composer.model.markdown == "a||b||")
        let background: UIColor? = attribute(.backgroundColor, at: 1, in: composer)
        #expect(background == composer.style.spoilerBackground)
        expectInSync(composer)
    }

    @Test func mentionInASpoilerIsMarked() {
        let composer = makeComposer()
        composer.setContent(html: "<span data-mx-spoiler><a href=\"https://matrix.to/#/@a:x.org\">Alice</a></span>")
        let attachment: NSTextAttachment? = attribute(.attachment, at: 0, in: composer)
        let background: UIColor? = attribute(.backgroundColor, at: 0, in: composer)
        #expect(attachment != nil)
        #expect(background == composer.style.spoilerBackground)
    }

    // MARK: Headings

    @Test func headingFontsScaleFromTheStyle() throws {
        let composer = makeComposer()
        composer.style.font = .systemFont(ofSize: 20)
        composer.setContent(markdown: "# a `c`\n###### f\ntext")
        #expect(try #require(pointSize(at: 0, in: composer)) == 32)
        let code = try #require(pointSize(at: 2, in: composer))
        #expect(abs(code - composer.style.codeFont.pointSize * 1.6) < 0.01)
        #expect(try #require(pointSize(at: 4, in: composer)) == 20)
        #expect(try #require(pointSize(at: 6, in: composer)) == 20)
        let heading: UIFont = try #require(attribute(.font, at: 0, in: composer))
        let text: UIFont = try #require(attribute(.font, at: 6, in: composer))
        #expect(heading.fontDescriptor.symbolicTraits.contains(.traitBold))
        #expect(!text.fontDescriptor.symbolicTraits.contains(.traitBold))
    }

    @Test func headingScalesCanBeShort() {
        var style = ComposerStyle(font: .systemFont(ofSize: 10), headingScales: [3, 2])
        #expect((1...6).map { style.headingFont(level: $0).pointSize } == [30, 20, 20, 20, 20, 20])
        style.headingScales = []
        #expect(style.headingFont(level: 1).pointSize == 10)
    }

    @Test func headingsFollowDynamicType() throws {
        let composer = makeComposer()
        composer.setContent(markdown: "# a\nb")
        func sizes() throws -> (heading: CGFloat, text: CGFloat) {
            (try #require(pointSize(at: 0, in: composer)), try #require(pointSize(at: 2, in: composer)))
        }
        let window = try #require(composer.textView.window)
        window.traitOverrides.preferredContentSizeCategory = .large
        window.layoutIfNeeded()
        let normal = try sizes()
        #expect(normal.text == 17)
        window.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
        window.layoutIfNeeded()
        let large = try sizes()
        #expect(large.text == 33)
        #expect(abs(large.heading / large.text - normal.heading / normal.text) < 0.001)

        // Typing restyles from the style, which must not bring the old size back.
        composer.textView.insertText("c")
        let typed = try sizes()
        #expect(typed == large)

        window.traitOverrides.preferredContentSizeCategory = .large
        window.layoutIfNeeded()
        let restored = try sizes()
        #expect(restored == normal)
    }

    @Test func onlyTextStyleFontsFollowDynamicType() {
        let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityLarge)
        let large = UITraitCollection(preferredContentSizeCategory: .large)
        let body = UIFont.preferredFont(forTextStyle: .body, compatibleWith: large)
        func size(_ font: UIFont) -> CGFloat { ComposerStyle(font: font).compatible(with: traits).font.pointSize }
        #expect(size(body) == 33)
        #expect(size(UIFont(descriptor: body.fontDescriptor, size: 18.5)) == 18.5)
        #expect(size(.systemFont(ofSize: 17)) == 17)
        #expect(ComposerStyle(font: body).compatible(with: large).font == body)
        #expect(ComposerStyle(font: body, codeFont: .systemFont(ofSize: 9)).compatible(with: traits).codeFont.pointSize == 9)
    }

    @Test func typingAHeading() throws {
        let composer = makeComposer()
        composer.textView.insertText("#")
        #expect(composer.suggestion?.key == .hash)
        composer.textView.insertText(" ")
        #expect(composer.suggestion == nil)
        #expect(composer.actionStates[.heading1] == .reversed)
        composer.textView.insertText("T")
        #expect(composer.model.markdown == "# T")
        let bodySize = composer.style.font.pointSize
        #expect(try #require(pointSize(at: 0, in: composer)) > bodySize)
        expectInSync(composer)

        composer.textView.insertText("\n")
        composer.textView.insertText("x")
        #expect(composer.model.markdown == "# T\nx")
        #expect(try #require(pointSize(at: 2, in: composer)) == bodySize)
        expectInSync(composer)
    }

    @Test func backspaceAtTheStartOfAHeading() {
        let composer = makeComposer()
        composer.setContent(markdown: "## T")
        composer.textView.selectedRange = NSRange(location: 0, length: 0)
        composer.textView.deleteBackward()
        #expect(composer.model.markdown == "T")
        expectInSync(composer)
    }

    @Test func typingDoesNotRestyleUnchangedText() {
        let composer = makeComposer()
        composer.setContent(html: "<h1>T <img data-mx-emoticon src=\"mxc://a/b\" alt=\":x:\"> <span data-mx-spoiler>s</span></h1>")
        composer.textView.selectedRange = NSRange(location: composer.model.document.length, length: 0)
        let counter = EditCounter(storage: composer.textView.textStorage)
        composer.textView.insertText("a")
        composer.textView.insertText("b")
        #expect(counter.edits == 2)
        expectInSync(composer)
    }

    // MARK: Custom emoji

    @Test func emojiWithoutAnImageShowsItsShortcode() throws {
        let string = renderer().attributedString(for: Document(paragraphs: [Paragraph(inlines: [.text("a", .plain), .customEmoji(party)])]))
        #expect(string.string == "a\u{FFFC}")
        let attachment = try #require(string.attribute(.attachment, at: 1, effectiveRange: nil) as? NSTextAttachment)
        #expect(attachment.image?.accessibilityLabel == "Party parrot")
        let font = ComposerStyle.standard.font
        #expect(attachment.bounds.width > (":party" as NSString).size(withAttributes: [.font: font]).width)
        #expect(attachment.bounds.height == ceil(font.lineHeight))
    }

    @Test func emojiImageIsAsTallAsTheLine() throws {
        let image = square(100)
        let line = ceil(ComposerStyle.standard.font.lineHeight)
        func bounds(_ image: UIImage, headingLevel: Int? = nil) throws -> CGRect {
            let document = Document(paragraphs: [Paragraph(headingLevel: headingLevel, inlines: [.customEmoji(party)])])
            let string = renderer(image: { _, _ in image }).attributedString(for: document)
            return try #require(string.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment).bounds
        }
        #expect(try bounds(image).size == CGSize(width: line, height: line))
        #expect(try bounds(image, headingLevel: 1).height == ceil(ComposerStyle.standard.headingFont(level: 1).lineHeight))
        let wide = try bounds(square(10, width: 200))
        #expect(wide.width == line * 4)
        #expect(abs(wide.height - line / 5) < 0.01)
        #expect(image.accessibilityLabel == nil)
    }

    @Test func imageThatLoadsLaterReplacesTheShortcode() throws {
        var loaded: UIImage?
        var refreshes: [@MainActor () -> Void] = []
        let cache = MentionAttachmentCache()
        var changes = 0
        var renderer = renderer(image: { _, refresh in
            if loaded == nil { refreshes.append(refresh) }
            return loaded
        }, cache: cache)
        renderer.onCustomEmojiChange = { changes += 1 }
        var hidden = party
        hidden.spoiler = Spoiler()
        let mention = Mention(kind: .user, url: nil, displayText: "Alice")
        let document = Document(paragraphs: [Paragraph(inlines: [.mention(mention), .customEmoji(party), .customEmoji(hidden)])])
        func attachments() -> [NSTextAttachment?] {
            let string = renderer.attributedString(for: document)
            return (0..<3).map { string.attribute(.attachment, at: $0, effectiveRange: nil) as? NSTextAttachment }
        }

        let before = attachments()
        #expect(attachments() == before)
        #expect(refreshes.count == 2)

        loaded = square(50)
        let refresh = try #require(refreshes.first)
        refresh()
        #expect(changes == 1)
        let after = attachments()
        #expect(after[0] === before[0])
        for index in 1...2 {
            #expect(after[index] !== before[index])
            #expect(after[index]?.bounds.width == ceil(ComposerStyle.standard.font.lineHeight))
        }
    }

    @Test func emojiIsKeptInTheFieldAndDeletedWhole() {
        let composer = makeComposer()
        composer.setContent(html: "a<img data-mx-emoticon src=\"mxc://a/b\" alt=\":x:\" title=\":x:\" height=\"32\" />")
        let attachment: NSTextAttachment? = attribute(.attachment, at: 1, in: composer)
        #expect(attachment != nil)
        #expect(composer.content.markdown == "a:x:")
        expectInSync(composer)
        composer.textView.deleteBackward()
        #expect(composer.model.plainText == "a")
        expectInSync(composer)
    }

    @Test func plainTextModeKeepsRichContent() {
        let composer = makeComposer()
        let html = "<h2>T</h2><span data-mx-spoiler=\"r\">s</span> <img data-mx-emoticon src=\"mxc://a/b\" alt=\":x:\" title=\":x:\" height=\"32\" />"
        composer.setContent(html: html)
        composer.isPlainTextMode = true
        #expect(composer.content.html == html)
        composer.isPlainTextMode = false
        #expect(composer.content.html == html)
        expectInSync(composer)
    }

    /// Written only when `SNAPSHOT_DIR` is set, like the images of `SnapshotTests`.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func image(style: UIUserInterfaceStyle) throws {
        guard let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { return }
        let composer = makeComposer(width: 360, style: style)
        composer.setContent(html: """
        <h1>Heading 1 with <code>code</code></h1><h2>Heading 2</h2><h3>Heading 3 <img data-mx-emoticon src="mxc://a/b" alt=":party:"></h3>\
        <h6>Heading 6</h6>Text with <span data-mx-spoiler>a spoiler, <b>bold</b> and \
        <a href="https://matrix.to/#/@a:x.org">Alice</a></span> and <img data-mx-emoticon src="mxc://a/b" alt=":party:"> <code>code</code>\
        <ul><li><h2>In a list</h2></li><li>item</li></ul><blockquote><h3>In a quote</h3>quoted</blockquote>
        """)
        let textView = composer.textView
        textView.frame.size.height = textView.sizeThatFits(CGSize(width: 360, height: CGFloat.greatestFiniteMagnitude)).height
        textView.window?.frame.size.height = textView.frame.height
        textView.window?.layoutIfNeeded()
        if let layoutManager = textView.textLayoutManager {
            layoutManager.ensureLayout(for: layoutManager.documentRange)
            layoutManager.textViewportLayoutController.layoutViewport()
        }
        let image = UIGraphicsImageRenderer(bounds: textView.bounds).image { context in
            UIColor.systemBackground.resolvedColor(with: textView.traitCollection).setFill()
            context.fill(textView.bounds)
            textView.layer.render(in: context.cgContext)
        }
        let name = style == .dark ? "rich-content-dark" : "rich-content-light"
        try #require(image.pngData()).write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
    }
}
#endif
