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
