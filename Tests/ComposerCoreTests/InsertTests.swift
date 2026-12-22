import Testing
@testable import ComposerCore

@Suite struct InsertTests {
    @Test func insertsInlineContent() {
        var m = model("a|b")
        m.insert(Document(html: "<b>x</b>"))
        #expect(m.debugMarkup == "a<b>x</b>|b")
    }

    @Test func mergesFirstAndLastParagraphs() {
        var m = model("a|b")
        m.insert(Document(html: "<p>x</p><ul><li>y</li></ul>"))
        #expect(m.debugMarkup == "ax\n- y|b")
    }

    @Test func plainParagraphsTakeCurrentBlocks() {
        var m = model("- a|")
        m.insert(Document(html: "<p>x</p><p>y</p>"))
        #expect(m.debugMarkup == "- ax\n- y|")
    }

    @Test func dropsEmptyLineBeforePastedBlock() {
        var m = model("|")
        m.insert(Document(html: "<ul><li>a</li><li>b</li></ul>"))
        #expect(m.debugMarkup == "- a\n- b|")
    }

    @Test func replacesSelection() {
        var m = model("a{bc}|d")
        m.insert(Document(html: "<p>x</p><p>y</p>"))
        #expect(m.debugMarkup == "ax\ny|d")
    }

    @Test func codeBlockGetsPlainText() {
        var m = model("``` |")
        m.insert(Document(html: "<b>x</b><p>y</p>"))
        #expect(m.debugMarkup == "``` x\n``` y|")
    }

    @Test func isOneUndoStep() {
        var m = model("a|")
        m.insert(Document(html: "<p>x</p><blockquote>y</blockquote>"))
        #expect(m.debugMarkup == "ax\n> y|")
        m.apply(.undo)
        #expect(m.debugMarkup == "a|")
    }

    @Test func emptyFragmentDoesNothing() {
        var m = model("a|")
        #expect(m.insert(Document()).textUpdate == .keep)
    }
}

@Suite struct SliceTests {
    @Test func singleParagraphSliceDropsBlocks() {
        let doc = document("- a<b>bc</b>d")
        #expect(doc.slice(TextRange(start: 1, end: 3)).debugDescription == "<b>bc</b>")
    }

    @Test func multiParagraphSliceKeepsBlocks() {
        let doc = document("ab\n- cd\n> ef")
        #expect(doc.slice(TextRange(start: 1, end: 7)).debugDescription == "b\n- cd\n> e")
    }

    @Test func copyThenPasteRoundTrips() {
        var m = model("x|")
        let source = document("a\n- <b>b</b>\nc")
        m.insert(source.slice(TextRange(start: 0, end: source.length)))
        #expect(m.debugMarkup == "xa\n- <b>b</b>\nc|")
    }
}

@Suite struct CharacterLimitTests {
    @Test func typingStopsAtTheLimit() {
        var m = ComposerModel()
        m.characterLimit = 5
        m.type("hello world")
        #expect(m.plainText == "hello")
        #expect(m.characterCount == 5)
    }

    @Test func pasteIsTruncated() {
        var m = model("ab|")
        m.characterLimit = 4
        m.replaceText("cdef")
        #expect(m.debugMarkup == "abcd|")
    }

    @Test func replacingFreesRoom() {
        var m = model("{abc}|")
        m.characterLimit = 3
        m.replaceText("xyz!")
        #expect(m.plainText == "xyz")
    }

    @Test func deletingIsAlwaysAllowed() {
        var m = model("abc|")
        m.characterLimit = 2
        m.backspace()
        #expect(m.plainText == "ab")
    }
}
