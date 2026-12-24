#if canImport(UIKit)
import Testing
import UIKit
@testable import SwiftlyComposer

/// Writing Tools isn't available in the simulator, so these tests change the text storage
/// and call the delegate the way a session does.
@MainActor
@Suite(.serialized) struct WritingToolsTests {
    private static let alice = "[Alice](https://matrix.to/#/@alice:x.org)"

    /// Runs a session in which `change` edits the text.
    private func rewrite(_ composer: ComposerViewModel, _ change: (NSTextStorage) -> Void) {
        let textView = composer.textView
        composer.sync.textViewWritingToolsWillBegin(textView)
        change(textView.textStorage)
        composer.sync.textViewDidChange(textView)
        composer.sync.textViewWritingToolsDidEnd(textView)
    }

    private func replace(_ old: String, with new: String, in storage: NSTextStorage, attributes: [NSAttributedString.Key: Any]? = nil) {
        let range = (storage.string as NSString).range(of: old)
        if let attributes {
            storage.replaceCharacters(in: range, with: NSAttributedString(string: new, attributes: attributes))
        } else {
            storage.replaceCharacters(in: range, with: new)
        }
    }

    @Test func resultIsOneUndoStep() {
        let composer = makeComposer()
        composer.textView.insertText("their going")
        var changes = 0
        composer.onContentChange = { changes += 1 }
        let textView = composer.textView
        composer.sync.textViewWritingToolsWillBegin(textView)
        for (old, new) in [("their", "They"), ("They", "They're"), ("going", "leaving")] {
            replace(old, with: new, in: textView.textStorage)
            composer.sync.textViewDidChange(textView)
            composer.sync.textViewDidChangeSelection(textView)
            #expect(composer.model.plainText == "their going")
        }
        #expect(changes == 0)
        composer.sync.textViewWritingToolsDidEnd(textView)
        #expect(changes == 1)
        #expect(composer.model.plainText == "They're leaving")
        expectInSync(composer)

        composer.textView.undoManager?.undo()
        #expect(composer.model.plainText == "their going")
        expectInSync(composer)
        #expect(composer.actionStates[.redo] == .enabled)
        composer.textView.undoManager?.redo()
        #expect(composer.model.plainText == "They're leaving")
        #expect(composer.actionStates[.redo] == .disabled)
        expectInSync(composer)
    }

    @Test func rewritingAHeadingKeepsItsLevel() {
        let composer = makeComposer()
        composer.setContent(html: "<h2>their plan</h2><p>text</p>")
        rewrite(composer) { replace("their", with: "The", in: $0) }
        #expect(composer.model.html == "<h2>The plan</h2><p>text</p>")
        expectInSync(composer)
    }

    @Test func rewritingNeverRevealsASpoiler() {
        let composer = makeComposer()
        composer.setContent(html: "<p>they <span data-mx-spoiler=\"ending\">dies</span> their</p>")
        let text = composer.textView.text as NSString
        let protected = composer.sync.textView(composer.textView, writingToolsIgnoredRangesInEnclosingRange: NSRange(location: 0, length: text.length))
        #expect(protected.map { text.substring(with: $0.rangeValue) } == ["dies"])
        rewrite(composer) { replace("their", with: "there", in: $0) }
        #expect(composer.model.html == "<p>they <span data-mx-spoiler=\"ending\">dies</span> there</p>")

        composer.isPlainTextMode = true
        let source = composer.textView.text as NSString
        let inSource = composer.sync.textView(composer.textView, writingToolsIgnoredRangesInEnclosingRange: NSRange(location: 0, length: source.length))
        #expect(inSource.contains { source.substring(with: $0.rangeValue).contains("dies") })
    }

    @Test func historyContinuesAcrossTheResult() {
        let composer = makeComposer()
        composer.textView.insertText("one")
        composer.apply(.unorderedList)
        rewrite(composer) { replace("one", with: "First", in: $0) }
        composer.textView.selectedRange = NSRange(location: 5, length: 0)
        composer.textView.insertText("!")
        #expect(composer.model.markdown == "- First!")

        let states = ["- First", "- one", "one", ""]
        for state in states {
            #expect(composer.actionStates[.undo] == .enabled)
            composer.apply(.undo)
            #expect(composer.model.markdown == state)
            expectInSync(composer)
        }
        #expect(composer.actionStates[.undo] == .disabled)
        for state in ["one", "- one", "- First", "- First!"] {
            #expect(composer.actionStates[.redo] == .enabled)
            composer.apply(.redo)
            #expect(composer.model.markdown == state)
            expectInSync(composer)
        }
        #expect(composer.actionStates[.redo] == .disabled)

        // A new edit forgets what was undone, and new content forgets everything.
        composer.apply(.undo)
        composer.apply(.undo)
        composer.textView.insertText("x")
        #expect(composer.actionStates[.redo] == .disabled)
        composer.setContent(markdown: "new")
        #expect(composer.actionStates[.undo] == .disabled)
    }

    @Test func settingsSurviveUndo() {
        let composer = makeComposer()
        composer.textView.insertText("a b")
        rewrite(composer) { replace("a b", with: "A, b", in: $0) }
        composer.characterLimit = 7
        composer.apply(.undo)
        #expect(composer.characterLimit == 7)
    }

    @Test func discardedResultChangesNothing() {
        let composer = makeComposer()
        composer.setContent(markdown: "**teh** \(Self.alice)\n\n- item")
        let html = composer.model.html
        var changes = 0
        composer.onContentChange = { changes += 1 }
        rewrite(composer) { storage in
            let original = NSAttributedString(attributedString: storage)
            replace("teh", with: "the", in: storage)
            storage.setAttributedString(original)
        }
        #expect(composer.model.html == html)
        #expect(composer.actionStates[.undo] == .disabled)
        #expect(changes == 0)
        expectInSync(composer)
    }

    @Test func mentionsBlocksAndFormatsStay() {
        let composer = makeComposer()
        composer.setContent(markdown: "hey \(Self.alice) **look** at teh `code`\n\n- frist\n- second\n\n> qoute")
        rewrite(composer) { storage in
            replace("teh", with: "the", in: storage)
            replace("frist", with: "first", in: storage)
            replace("qoute", with: "quote", in: storage)
        }
        #expect(composer.model.markdown == "hey \(Self.alice) **look** at the `code`\n\n- first\n- second\n\n> quote")
        #expect(composer.mentionsState.userIDs == ["@alice:x.org"])
        expectInSync(composer)
    }

    @Test func mentionsAreRecognisedWhenTheirPillsAreCopied() {
        let composer = makeComposer()
        composer.setContent(markdown: "\(Self.alice) and [Bob](https://matrix.to/#/@bob:x.org) r here")
        rewrite(composer) { storage in
            // A result built from scratch: other attachment objects, no attributes elsewhere.
            let result = NSMutableAttributedString(attachment: NSTextAttachment())
            result.append(NSAttributedString(string: " and \u{FFFC} are here."))
            storage.setAttributedString(result)
        }
        #expect(composer.model.plainText == "Alice and Bob are here.")
        #expect(Set(composer.mentionsState.userIDs) == ["@alice:x.org", "@bob:x.org"])
        expectInSync(composer)
    }

    @Test func repeatedMentionsAreKeptApartFromOthers() {
        let composer = makeComposer()
        let bob = "[Bob](https://matrix.to/#/@bob:x.org)"
        composer.setContent(markdown: "\(Self.alice) \(Self.alice)\(bob) hi \(Self.alice)")
        rewrite(composer) { storage in
            storage.deleteCharacters(in: NSRange(location: 0, length: 2))
            replace("hi", with: "hello", in: storage)
        }
        #expect(composer.model.plainText == "AliceBob hello Alice")
        expectInSync(composer)
    }

    @Test func removedAndUnknownPlaceholdersLeaveNothingBehind() {
        let composer = makeComposer()
        composer.setContent(markdown: "hi \(Self.alice) ok")
        rewrite(composer) { $0.setAttributedString(NSAttributedString(string: "Hello \u{FFFC} and \u{FFFC}!")) }
        #expect(composer.model.plainText == "Hello Alice and !")
        expectInSync(composer)
    }

    @Test func formattingOfTheResultIsRead() throws {
        let composer = makeComposer()
        composer.textView.insertText("plain words here")
        let font = composer.style.font
        let bold = UIFont(descriptor: try #require(font.fontDescriptor.withSymbolicTraits(.traitBold)), size: font.pointSize)
        rewrite(composer) { storage in
            replace("plain", with: "bold", in: storage, attributes: [.font: bold])
            replace("words", with: "link", in: storage, attributes: [.font: font, .link: URL(string: "https://x.org")!])
            replace("here", with: "struck", in: storage, attributes: [.font: font, .strikethroughStyle: 1])
        }
        #expect(composer.model.markdown == "**bold** [link](https://x.org) ~~struck~~")
        expectInSync(composer)
    }

    @Test func mixedBlocksKeepTheirLines() {
        let composer = makeComposer()
        composer.setContent(markdown: "- won\n- too\n\ntext\n\n```\nlet a=1\n```")
        rewrite(composer) { $0.setAttributedString(NSAttributedString(string: "one\ntwo\nThe text\nlet a=1")) }
        #expect(composer.model.markdown == "- one\n- two\n\nThe text\n\n```\nlet a=1\n```")
        expectInSync(composer)
        composer.apply(.undo)
        #expect(composer.model.markdown == "- won\n- too\n\ntext\n\n```\nlet a=1\n```")
    }

    @Test func linesArePairedWithTheirOrigins() {
        #expect(WritingToolsSession.origins(of: ["a", "B", "c"], in: ["a", "b", "c"]) == [0, 1, 2])
        #expect(WritingToolsSession.origins(of: ["a", "x", "y", "z", "c"], in: ["a", "b", "c"]) == [0, 1, 1, 1, 2])
        #expect(WritingToolsSession.origins(of: ["a", "c"], in: ["a", "b", "c"]) == [0, 2])
        #expect(WritingToolsSession.origins(of: ["a", "n", "b"], in: ["a", "b"]) == [0, nil, 1])
        #expect(WritingToolsSession.origins(of: ["X"], in: ["a", "b"]) == [0])
        #expect(WritingToolsSession.origins(of: ["x", "y"], in: [""]) == [0, 0])
    }

    @Test func returnAndBackspaceBelongToTheSession() {
        let composer = makeComposer()
        composer.returnKeyBehavior = .send
        composer.textView.insertText("text")
        var sent = 0
        composer.onSend = { _ in sent += 1 }
        composer.sync.textViewWritingToolsWillBegin(composer.textView)
        #expect(composer.sync.textView(composer.textView, shouldChangeTextIn: NSRange(location: 4, length: 0), replacementText: "\n"))
        #expect(!composer.sync.handleReturn())
        #expect(!composer.sync.handleBackspaceAtParagraphStart())
        #expect(sent == 0)
        composer.sync.textViewWritingToolsDidEnd(composer.textView)
    }

    @Test func sendingTakesWhatIsShown() {
        let composer = makeComposer()
        composer.textView.insertText("teh")
        var bodies: [String] = []
        composer.onSend = { if case .text(let content, _, _) = $0 { bodies.append(content.markdown) } }
        composer.sync.textViewWritingToolsWillBegin(composer.textView)
        replace("teh", with: "the", in: composer.textView.textStorage)
        composer.send()
        #expect(bodies == ["the"])
        #expect(composer.isEmpty)
        // The session's own end comes too late to matter.
        composer.sync.textViewWritingToolsDidEnd(composer.textView)
        #expect(composer.isEmpty)
        expectInSync(composer)
    }

    @Test func appearanceChangesWaitForTheEnd() {
        let composer = makeComposer()
        composer.setContent(markdown: "teh \(Self.alice)")
        composer.sync.textViewWritingToolsWillBegin(composer.textView)
        replace("teh", with: "the", in: composer.textView.textStorage)
        composer.theme.text.font = .systemFont(ofSize: 31)
        #expect(composer.textView.textStorage.string.hasPrefix("the"))
        composer.sync.textViewWritingToolsDidEnd(composer.textView)
        #expect(composer.model.markdown == "the \(Self.alice)")
        #expect((composer.textView.textStorage.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)?.pointSize == 31)
        expectInSync(composer)
    }

    @Test func markdownSourceIsRewrittenAsText() {
        let composer = makeComposer()
        composer.characterLimit = 8
        composer.isPlainTextMode = true
        composer.textView.insertText("**teh**")
        rewrite(composer) { replace("teh", with: "the one", in: $0) }
        #expect(composer.plainText == "**the one**")
        #expect(composer.isOverCharacterLimit)
    }

    @Test func leavingMarkdownModeTakesTheResultAlong() {
        let composer = makeComposer()
        composer.isPlainTextMode = true
        composer.textView.insertText("**teh**")
        composer.sync.textViewWritingToolsWillBegin(composer.textView)
        replace("teh", with: "the", in: composer.textView.textStorage)
        composer.isPlainTextMode = false
        #expect(composer.model.markdown == "**the**")
        expectInSync(composer)
    }

    @Test func enteringMarkdownModeTakesTheResultAlong() {
        let composer = makeComposer()
        composer.setContent(markdown: "**teh**")
        composer.sync.textViewWritingToolsWillBegin(composer.textView)
        replace("teh", with: "the", in: composer.textView.textStorage)
        composer.isPlainTextMode = true
        #expect(composer.textView.text == "**the**")
    }

    // MARK: Settings and protected text

    @Test func optionsAreDeclared() {
        let textView = makeComposer().textView
        #expect(textView.allowedWritingToolsResultOptions == [.plainText, .richText])
        textView.isPlainTextMode = true
        #expect(textView.allowedWritingToolsResultOptions == .plainText)
        textView.allowsWritingTools = false
        #expect(textView.writingToolsBehavior == .none)
        textView.allowsWritingTools = true
        #expect(textView.writingToolsBehavior == .default)
    }

    private func protected(_ composer: ComposerViewModel, in range: NSRange? = nil) -> [String] {
        let textView = composer.textView
        let range = range ?? NSRange(location: 0, length: textView.textStorage.length)
        let enclosing = (textView.textStorage.string as NSString).substring(with: range) as NSString
        return composer.sync.textView(textView, writingToolsIgnoredRangesInEnclosingRange: range)
            .map { enclosing.substring(with: $0.rangeValue) }
    }

    @Test func mentionsCodeAndLinksAreProtected() {
        let composer = makeComposer()
        composer.setContent(markdown: "hi \(Self.alice) see [docs](https://x.org) or `run` at https://y.org/a now\n\n```\nlet a\nlet b\n```")
        #expect(protected(composer) == ["\u{FFFC}", "docs", "run", "https://y.org/a", "let a\nlet b"])
        // Ranges count from the start of the enclosing range.
        #expect(protected(composer, in: NSRange(location: 5, length: 10)) == ["docs"])
        #expect(protected(composer, in: NSRange(location: 0, length: 2)) == [])
    }

    @Test func markdownSourceIsProtected() {
        let composer = makeComposer()
        composer.isPlainTextMode = true
        composer.textView.insertText("hi \(Self.alice) see `run` now\n```\nlet a\n```")
        #expect(protected(composer) == [Self.alice, "`run`", "```\nlet a\n```"])
    }
}
#endif
