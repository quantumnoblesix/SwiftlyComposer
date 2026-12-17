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
}
#endif
