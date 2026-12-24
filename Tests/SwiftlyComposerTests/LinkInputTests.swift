#if canImport(UIKit)
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import SwiftlyComposer

@MainActor
@Suite(.serialized) struct LinkInputTests {
    private func pasteboard(_ string: String, html: String? = nil) -> UIPasteboard {
        let pasteboard = UIPasteboard.withUniqueName()
        var item: [String: Any] = [UTType.utf8PlainText.identifier: string]
        if let html { item[UTType.html.identifier] = Data(html.utf8) }
        pasteboard.setItems([item])
        return pasteboard
    }

    private func makeComposer(_ markdown: String, selecting range: NSRange) -> ComposerViewModel {
        let composer = SwiftlyComposerTests.makeComposer()
        composer.setContent(markdown: markdown)
        composer.textView.selectedRange = range
        return composer
    }

    // MARK: ⌘K

    @Test func commandKIsOfferedWithAHandler() {
        let composer = makeComposer("see docs", selecting: NSRange(location: 4, length: 4))
        #expect(!press("k", .command, in: composer))
        var actions: [LinkAction] = []
        composer.sync.onEditLink = { actions.append(composer.linkAction) }
        #expect(press("k", .command, in: composer))
        #expect(actions == [.create])
    }

    @Test func commandKCommitsComposedText() {
        let composer = SwiftlyComposerTests.makeComposer()
        composer.sync.onEditLink = {}
        composer.textView.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        #expect(press("k", .command, in: composer))
        #expect(composer.textView.markedTextRange == nil)
        #expect(composer.model.plainText == "か")
    }

    @Test func commandKIsNotOfferedWhereLinksAreNotAllowed() {
        let composer = makeComposer("```\ncode\n```", selecting: NSRange(location: 0, length: 4))
        composer.sync.onEditLink = {}
        #expect(!press("k", .command, in: composer))
        composer.setContent(markdown: "text")
        composer.isPlainTextMode = true
        #expect(!press("k", .command, in: composer))
    }

    // MARK: Pasting a link

    @Test(arguments: ["https://x.org/a?b=c#d", "http://x.org", "mailto:a@x.org", "  https://x.org/a\n", "HTTPS://x.org"])
    func pastingALinkOverTextLinksIt(url: String) {
        let composer = makeComposer("see **the** docs", selecting: NSRange(location: 4, length: 8))
        composer.sync.paste(from: pasteboard(url))
        let link = url.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(composer.model.plainText == "see the docs")
        #expect(composer.model.document.html == "<p>see <a href=\"\(link)\"><strong>the</strong> docs</a></p>")
        expectInSync(composer)
        composer.apply(.undo)
        #expect(composer.model.markdown == "see **the** docs")
        #expect(composer.actionStates[.undo] == .disabled)
        expectInSync(composer)
    }

    @Test func aCopiedWebLinkCountsAsItsAddress() {
        let composer = makeComposer("docs", selecting: NSRange(location: 0, length: 4))
        composer.sync.paste(from: pasteboard("https://x.org", html: "<a href=\"https://x.org\">https://x.org</a>"))
        #expect(composer.model.markdown == "[docs](https://x.org)")
    }

    @Test func pastingOverALinkChangesIt() {
        let composer = makeComposer("[docs](https://old.org)", selecting: NSRange(location: 0, length: 4))
        composer.sync.paste(from: pasteboard("https://x.org"))
        #expect(composer.model.markdown == "[docs](https://x.org)")
    }

    @Test func pastingOverPartlyLinkedTextLinksAllOfIt() {
        let composer = makeComposer("see [docs](https://old.org)", selecting: NSRange(location: 0, length: 8))
        composer.sync.paste(from: pasteboard("https://x.org"))
        #expect(composer.model.markdown == "[see docs](https://x.org)")
        expectInSync(composer)
        composer.apply(.undo)
        #expect(composer.model.markdown == "see [docs](https://old.org)")
        composer.apply(.redo)
        #expect(composer.model.markdown == "[see docs](https://x.org)")
    }

    @Test(arguments: ["two https://x.org", "https://x.org https://y.org", "ftp://x.org", "x.org", "mailto:", "https://", "javascript:alert(1)"])
    func otherTextReplacesTheSelection(text: String) {
        let composer = makeComposer("docs", selecting: NSRange(location: 0, length: 4))
        composer.sync.paste(from: pasteboard(text))
        #expect(composer.model.plainText == text)
    }

    @Test func linksArePastedAsTextWhereTheyCannotBeLinked() {
        let url = "https://x.org"
        // Nothing selected.
        var composer = makeComposer("docs", selecting: NSRange(location: 4, length: 0))
        composer.sync.paste(from: pasteboard(url))
        #expect(composer.model.markdown == "docshttps://x.org")
        // Code, inline and in a block.
        composer = makeComposer("```\ncode\n```", selecting: NSRange(location: 0, length: 4))
        composer.sync.paste(from: pasteboard(url))
        #expect(composer.model.plainText == url)
        composer = makeComposer("`code`", selecting: NSRange(location: 0, length: 4))
        composer.sync.paste(from: pasteboard(url))
        #expect(composer.model.plainText == url)
        // A mention.
        composer = makeComposer("[Alice](https://matrix.to/#/@alice:x.org) hi", selecting: NSRange(location: 0, length: 4))
        composer.sync.paste(from: pasteboard(url))
        #expect(composer.model.plainText == url)
        expectInSync(composer)
    }
}
#endif
