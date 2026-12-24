#if canImport(UIKit)
import Testing
import UIKit
@testable import SwiftlyComposer

/// Marked-text (IME) composition, dictation and other system-keyboard input.
@MainActor
@Suite(.serialized) struct InputMethodTests {
    @Test func compositionReachesModelWhenCommitted() {
        let composer = makeComposer()
        let textView = composer.textView
        textView.setMarkedText("n", selectedRange: NSRange(location: 1, length: 0))
        textView.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0))
        textView.setMarkedText("日本", selectedRange: NSRange(location: 2, length: 0))
        #expect(composer.model.plainText == "")
        textView.unmarkText()
        #expect(composer.model.plainText == "日本")
        expectInSync(composer)
    }

    @Test func compositionCommittedByInsertingText() {
        let composer = makeComposer()
        composer.textView.insertText("a ")
        composer.textView.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        composer.textView.insertText("日本")
        #expect(composer.model.plainText == "a 日本")
        expectInSync(composer)
    }

    @Test func composedTextTakesPendingFormat() {
        let composer = makeComposer()
        composer.textView.insertText("x")
        composer.apply(.bold)
        composer.textView.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        composer.textView.unmarkText()
        #expect(composer.model.markdown == "x**か**")
        expectInSync(composer)
    }

    @Test func commandDuringCompositionCommitsFirst() {
        let composer = makeComposer()
        composer.textView.setMarkedText("abc", selectedRange: NSRange(location: 3, length: 0))
        composer.apply(.unorderedList)
        #expect(composer.textView.markedTextRange == nil)
        #expect(composer.model.markdown == "- abc")
        expectInSync(composer)
    }

    @Test func dictationResultReachesModel() {
        let composer = makeComposer()
        let textView = composer.textView
        textView.insertText("Say ")
        let placeholder = textView.insertDictationResultPlaceholder
        #expect(textView.isAwaitingDictation)
        #expect(composer.model.plainText == "Say ")
        textView.removeDictationResultPlaceholder(placeholder, willInsertResult: true)
        textView.insertText("hello")
        #expect(composer.model.plainText == "Say hello")
        expectInSync(composer)
    }

    // MARK: - Keyboard editing on formatted text

    private func replace(_ composer: ComposerViewModel, _ range: NSRange, with text: String) throws {
        let textView = composer.textView
        let start = try #require(textView.position(from: textView.beginningOfDocument, offset: range.location))
        let end = try #require(textView.position(from: start, offset: range.length))
        textView.replace(try #require(textView.textRange(from: start, to: end)), withText: text)
    }

    @Test func typingAtEndOfLinkDoesNotExtendIt() {
        let composer = makeComposer()
        composer.setContent(markdown: "[link](https://x.org)")
        composer.textView.insertText("s")
        #expect(composer.model.markdown == "[link](https://x.org)s")
        #expect(composer.textView.textStorage.attribute(.link, at: 4, effectiveRange: nil) == nil)
        expectInSync(composer)
    }

    @Test func typingInsideLinkExtendsIt() {
        let composer = makeComposer()
        composer.setContent(markdown: "[link](https://x.org)")
        composer.textView.selectedRange = NSRange(location: 2, length: 0)
        composer.textView.insertText("i")
        #expect(composer.model.markdown == "[liink](https://x.org)")
        #expect(composer.textView.textStorage.attribute(.link, at: 2, effectiveRange: nil) != nil)
        expectInSync(composer)
    }

    @Test func autocorrectionKeepsFormatting() throws {
        let composer = makeComposer()
        composer.setContent(markdown: "**teh** cat")
        try replace(composer, NSRange(location: 0, length: 3), with: "the")
        #expect(composer.model.markdown == "**the** cat")
        expectInSync(composer)
    }

    @Test func doubleSpaceInsertsPeriod() throws {
        let composer = makeComposer()
        composer.textView.insertText("Hello ")
        // What the keyboard does on the second space.
        try replace(composer, NSRange(location: 5, length: 1), with: ". ")
        #expect(composer.model.plainText == "Hello. ")
        expectInSync(composer)
    }

    @Test func acceptingAPredictionReplacesTheWord() throws {
        let composer = makeComposer()
        composer.setContent(markdown: "*Good* mor")
        try replace(composer, NSRange(location: 5, length: 3), with: "morning ")
        #expect(composer.model.markdown == "*Good* morning ")
        #expect(composer.model.plainText == "Good morning ")
        expectInSync(composer)
    }

    // MARK: - Auto formatting through the keyboard

    @Test func markdownShortcutsConvertWhileTyping() {
        let composer = makeComposer()
        for character in "- **bold** text" {
            composer.textView.insertText(String(character))
        }
        #expect(composer.model.markdown == "- **bold** text")
        #expect(composer.model.document.paragraphs[0].containers == [.list(.unordered)])
        expectInSync(composer)
    }

    @Test func editMenuOffersFormats() throws {
        let composer = makeComposer()
        composer.setContent(markdown: "**word** plain")
        composer.textView.selectedRange = NSRange(location: 0, length: 4)
        let range = try #require(composer.textView.selectedTextRange)
        let menu = try #require(composer.textView.editMenu(for: range, suggestedActions: []))
        let format = try #require(menu.children.compactMap { $0 as? UIMenu }.first { $0.title == "Format" })
        let actions = format.children.compactMap { $0 as? UIAction }
        #expect(actions.map(\.title) == ["Bold", "Italic", "Underline", "Strikethrough", "Code", "Spoiler"])
        #expect(actions.first?.state == .on)
    }
}
#endif
