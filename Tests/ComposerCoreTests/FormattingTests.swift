import Testing
@testable import ComposerCore

@Suite struct InlineFormatTests {
    @Test func togglesFormatAtCursorForNextText() {
        var m = model("abc|")
        m.apply(.bold)
        #expect(m.actionState(for: .bold) == .reversed)
        m.type("d")
        #expect(m.debugMarkup == "abc<b>d|</b>")
    }

    @Test func togglingTwiceAtCursorCancels() {
        var m = model("abc|")
        m.apply(.bold)
        m.apply(.bold)
        m.type("d")
        #expect(m.debugMarkup == "abcd|")
    }

    @Test func turnsFormatOffAtCursor() {
        var m = model("<b>abc|</b>")
        m.apply(.bold)
        m.type("d")
        #expect(m.debugMarkup == "<b>abc</b>d|")
    }

    @Test func movingTheCursorDropsPendingFormats() {
        var m = model("abc|")
        m.apply(.bold)
        m.select(.cursor(3))
        #expect(m.actionState(for: .bold) == .reversed)
        m.select(.cursor(1))
        #expect(m.actionState(for: .bold) == .enabled)
    }

    @Test func formatsSelection() {
        var m = model("he{llo}|")
        m.apply(.bold)
        #expect(m.debugMarkup == "he<b>{llo}|</b>")
    }

    @Test func unformatsSelection() {
        var m = model("<b>{hello}|</b>")
        m.apply(.bold)
        #expect(m.debugMarkup == "{hello}|")
    }

    @Test func partlyFormattedSelectionBecomesFullyFormatted() {
        var m = model("<b>{he</b>llo}|")
        #expect(m.actionState(for: .bold) == .enabled)
        m.apply(.bold)
        #expect(m.debugMarkup == "<b>{hello}|</b>")
    }

    @Test func formatsAcrossParagraphsButNotCode() {
        var m = model("a{b\n``` c\nd}|e")
        m.apply(.italic)
        #expect(m.debugMarkup == "a<i>{b</i>\n``` c\n<i>d</i>}|e")
    }

    @Test func inlineCodeReplacesOtherFormatsAndDisablesThem() {
        var m = model("<b>{hi}|</b>")
        m.apply(.inlineCode)
        #expect(m.debugMarkup == "<code>{hi}|</code>")
        #expect(m.actionState(for: .bold) == .disabled)
        #expect(m.actionState(for: .inlineCode) == .reversed)
    }

    @Test func reportsActiveFormatsAtCursor() {
        let m = model("<b><i>he|llo</i></b>")
        #expect(m.actionState(for: .bold) == .reversed)
        #expect(m.actionState(for: .italic) == .reversed)
        #expect(m.actionState(for: .underline) == .enabled)
        #expect(m.actionState(for: .undo) == .disabled)
    }

    @Test func inlineFormatsAreDisabledInCodeBlock() {
        let m = model("``` |a")
        #expect(m.actionState(for: .bold) == .disabled)
        #expect(m.actionState(for: .inlineCode) == .disabled)
    }
}

@Suite struct BlockFormatTests {
    @Test func togglesAndSwitchesLists() {
        var m = model("a{b\nc}|d")
        m.apply(.orderedList)
        #expect(m.debugMarkup == "1. a{b\n1. c}|d")
        m.apply(.unorderedList)
        #expect(m.debugMarkup == "- a{b\n- c}|d")
        #expect(m.actionState(for: .unorderedList) == .reversed)
        m.apply(.unorderedList)
        #expect(m.debugMarkup == "a{b\nc}|d")
    }

    @Test func selectionEndingAtParagraphStartExcludesThatParagraph() {
        var m = model("{a\n}|b")
        m.apply(.unorderedList)
        #expect(m.debugMarkup == "- {a\n}|b")
    }

    @Test func indentsAndUnindentsListItems() {
        var m = model("- a\n- |b")
        #expect(m.actionState(for: .indent) == .enabled)
        #expect(m.actionState(for: .unindent) == .disabled)
        m.apply(.indent)
        #expect(m.debugMarkup == "- a\n- - |b")
        #expect(m.actionState(for: .unindent) == .enabled)
        m.apply(.unindent)
        #expect(m.debugMarkup == "- a\n- |b")
    }

    @Test func firstListItemCannotBeIndented() {
        let m = model("text\n- |a")
        #expect(m.actionState(for: .indent) == .disabled)
    }

    @Test func togglesQuote() {
        var m = model("|a")
        m.apply(.quote)
        #expect(m.debugMarkup == "> |a")
        m.apply(.quote)
        #expect(m.debugMarkup == "|a")
    }

    @Test func quoteWrapsListItems() {
        var m = model("- |a")
        m.apply(.quote)
        #expect(m.debugMarkup == "> - |a")
    }

    @Test func listsAndQuotesAreDisabledInCodeBlock() {
        let m = model("``` |a")
        #expect(m.actionState(for: .orderedList) == .disabled)
        #expect(m.actionState(for: .quote) == .disabled)
        #expect(m.actionState(for: .codeBlock) == .reversed)
    }

    @Test func codeBlockDropsFormattingAndSplitsLineBreaks() {
        var m = model("<b>a|</b><br>b")
        m.apply(.codeBlock)
        #expect(m.debugMarkup == "``` a|\n``` b")
        m.apply(.codeBlock)
        #expect(m.debugMarkup == "a|\n``` b")
    }

    @Test func codeBlockSpellsOutMentionsAndKeepsCursor() {
        var m = model("<@Alice> |x")
        m.apply(.codeBlock)
        #expect(m.debugMarkup == "``` Alice |x")
    }

    @Test func codeBlockReplacesListItems() {
        var m = model("- {a\n- b}|")
        m.apply(.codeBlock)
        #expect(m.debugMarkup == "``` {a\n``` b}|")
    }

    @Test(arguments: [
        ("{a\n```swift b\nc}|", "```swift {a\n```swift b\n```swift c}|"),
        ("```swift {a\nb<br>c}|", "```swift {a\n```swift b\n```swift c}|"),
        ("``` {a\nb\n```swift c\nd}|", "``` {a\n``` b\n```swift c\n```swift d}|"),
    ])
    func codeBlockTakesTheLanguageOfSelectedCodeLines(markup: String, expected: String) {
        var m = model(markup)
        m.apply(.codeBlock)
        #expect(m.debugMarkup == expected)
        m.apply(.undo)
        #expect(m.debugMarkup == markup)
    }
}

@Suite struct UndoTests {
    @Test func typingIsUndoneWordByWord() {
        var m = ComposerModel()
        m.type("hello world")
        m.apply(.undo)
        #expect(m.debugMarkup == "hello |")
        m.apply(.undo)
        #expect(m.debugMarkup == "|")
        #expect(m.actionState(for: .undo) == .disabled)
        m.apply(.redo)
        #expect(m.debugMarkup == "hello |")
    }

    @Test func movingTheCursorStartsNewStep() {
        var m = model("ac|")
        m.type("x")
        m.select(.cursor(1))
        m.type("b")
        m.apply(.undo)
        #expect(m.debugMarkup == "a|cx")
    }

    @Test func backspacesAreGrouped() {
        var m = model("hello|")
        for _ in 0..<3 { m.backspace() }
        #expect(m.debugMarkup == "he|")
        m.apply(.undo)
        #expect(m.debugMarkup == "hello|")
    }

    @Test func formattingIsItsOwnStepAndRestoresSelection() {
        var m = model("{abc}|")
        m.apply(.bold)
        m.apply(.undo)
        #expect(m.debugMarkup == "{abc}|")
        m.apply(.redo)
        #expect(m.debugMarkup == "<b>{abc}|</b>")
    }

    @Test func newEditClearsRedo() {
        var m = ComposerModel()
        m.type("a")
        m.apply(.undo)
        #expect(m.actionState(for: .redo) == .enabled)
        m.type("b")
        #expect(m.actionState(for: .redo) == .disabled)
    }

    @Test func settingContentClearsHistory() {
        var m = ComposerModel()
        m.type("draft")
        m.clear()
        #expect(m.debugMarkup == "|")
        #expect(m.actionState(for: .undo) == .disabled)
    }
}

@Suite struct ContentTests {
    @Test func plainTextSpellsOutLineBreaksAndMentions() {
        let m = model("- a<br>b\n<@Alice> hi")
        #expect(m.plainText == "a\nb\nAlice hi")
    }

    @Test func plainTextDocument() {
        let document = Document(plainText: "one\r\ntwo")
        #expect(document.paragraphs.count == 2)
        #expect(document.renderedText == "one\ntwo")
    }

    @Test func updatesCarryDocumentAndActionStates() {
        var m = ComposerModel()
        let update = m.replaceText("a")
        #expect(update.textUpdate == .replaceAll(m.document, selection: .cursor(1)))
        #expect(update.actionStates[.undo] == .enabled)
    }
}
