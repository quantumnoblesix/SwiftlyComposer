import Testing
@testable import ComposerCore

@Suite struct TypingTests {
    @Test func typesIntoEmptyComposer() {
        var m = ComposerModel()
        m.type("hello")
        #expect(m.debugMarkup == "hello|")
        #expect(m.plainText == "hello")
    }

    @Test func replacesSelection() {
        var m = model("he{ll}|o")
        m.replaceText("y")
        #expect(m.debugMarkup == "hey|o")
    }

    @Test func continuesFormattingOfPreviousCharacter() {
        var m = model("<b>he|</b>")
        m.type("y")
        #expect(m.debugMarkup == "<b>hey|</b>")
    }

    @Test func takesFormattingOfNextCharacterAtParagraphStart() {
        var m = model("|<i>word</i>")
        m.type("a")
        #expect(m.debugMarkup == "<i>a|word</i>")
    }

    @Test func doesNotExtendLinkAtItsEnd() {
        var m = model("<a href=\"https://x.org\">link|</a>")
        m.type("s")
        #expect(m.debugMarkup == "<a href=\"https://x.org\">link</a>s|")
    }

    @Test func extendsLinkInsideIt() {
        var m = model("<a href=\"https://x.org\">li|nk</a>")
        m.type("i")
        #expect(m.debugMarkup == "<a href=\"https://x.org\">lii|nk</a>")
    }

    @Test func pastesMultipleLines() {
        var m = model("- a|")
        m.replaceText("b\nc\r\nd")
        #expect(m.debugMarkup == "- ab\n- c\n- d|")
    }

    @Test func insertsLineBreak() {
        var m = model("a|")
        m.insertLineBreak()
        m.type("b")
        #expect(m.debugMarkup == "a<br>b|")
    }

    @Test func lineBreakInCodeBlockStartsNewCodeLine() {
        var m = model("``` a|")
        m.insertLineBreak()
        #expect(m.debugMarkup == "``` a\n``` |")
    }

    @Test func typingInCodeBlockIsPlain() {
        var m = model("``` a|")
        m.type("b")
        #expect(m.debugMarkup == "``` ab|")
    }
}

@Suite struct DeletionTests {
    @Test func backspaceDeletesWholeGraphemeCluster() {
        var m = model("a👍🏽|")
        m.backspace()
        #expect(m.debugMarkup == "a|")
    }

    @Test func deleteRemovesNextCharacter() {
        var m = model("a|👨‍👩‍👧b")
        m.delete()
        #expect(m.debugMarkup == "a|b")
    }

    @Test func backspaceDeletesMentionAsOneUnit() {
        var m = model("hi <@Alice>|")
        m.backspace()
        #expect(m.debugMarkup == "hi |")
    }

    @Test func backspaceDeletesSelectionAcrossParagraphs() {
        var m = model("a{b\nc}|d")
        m.backspace()
        #expect(m.debugMarkup == "a|d")
    }

    @Test func backspaceJoinsParagraphs() {
        var m = model("one\n|two")
        m.backspace()
        #expect(m.debugMarkup == "one|two")
    }

    @Test func backspaceAtStartOfFirstParagraphDoesNothing() {
        var m = model("|a")
        let update = m.backspace()
        #expect(update.textUpdate == .keep)
        #expect(m.debugMarkup == "|a")
    }

    @Test func backspaceAtListItemStartLeavesList() {
        var m = model("- a\n- |b")
        m.backspace()
        #expect(m.debugMarkup == "- a\n|b")
    }

    @Test func backspaceAtNestedListItemStartOutdents() {
        var m = model("- a\n- - |b")
        m.backspace()
        #expect(m.debugMarkup == "- a\n- |b")
    }

    @Test func backspaceJoinsParagraphIntoPreviousListItem() {
        var m = model("- a\n|b")
        m.backspace()
        #expect(m.debugMarkup == "- a|b")
    }

    @Test func backspaceAtFirstCodeLineLeavesCodeBlock() {
        var m = model("``` |code")
        m.backspace()
        #expect(m.debugMarkup == "|code")
    }

    @Test func backspaceJoinsCodeLines() {
        var m = model("``` a\n``` |b")
        m.backspace()
        #expect(m.debugMarkup == "``` a|b")
    }

    @Test func backspaceAtFirstQuoteParagraphLeavesQuote() {
        var m = model("a\n> |b")
        m.backspace()
        #expect(m.debugMarkup == "a\n|b")
    }

    @Test func joiningIntoCodeBlockDropsFormatting() {
        var m = model("``` a|\n<b>b</b>")
        m.delete()
        #expect(m.debugMarkup == "``` a|b")
    }

    @Test func joinsKeepTheCodeBlockLanguage() {
        var m = model("```swift a\n```swift |b")
        m.backspace()
        #expect(m.debugMarkup == "```swift a|b")
        m = model("```swift a|\n<b>b</b><br><@Alice>")
        m.delete()
        #expect(m.debugMarkup == "```swift a|b\n```swift Alice")
        m.apply(.undo)
        #expect(m.debugMarkup == "```swift a|\n<b>b</b><br><@Alice>")
    }

    @Test func backspaceAtFirstLineAfterAnotherLanguageLeavesCodeBlock() {
        var m = model("```js a\n```swift |b")
        m.backspace()
        #expect(m.debugMarkup == "```js a\n|b")
    }

    @Test func deleteAtEndJoinsNextParagraph() {
        var m = model("a|\nb")
        m.delete()
        #expect(m.debugMarkup == "a|b")
    }
}

@Suite struct EnterTests {
    @Test func splitsParagraph() {
        var m = model("hel|lo")
        m.enter()
        #expect(m.debugMarkup == "hel\n|lo")
    }

    @Test func replacesSelectionThenSplits() {
        var m = model("a{bc}|d")
        m.enter()
        #expect(m.debugMarkup == "a\n|d")
    }

    @Test func continuesListThenLeavesItOnEmptyItem() {
        var m = model("- item|")
        m.enter()
        #expect(m.debugMarkup == "- item\n- |")
        m.enter()
        #expect(m.debugMarkup == "- item\n|")
    }

    @Test func emptyNestedItemOutdents() {
        var m = model("- a\n- - |")
        m.enter()
        #expect(m.debugMarkup == "- a\n- |")
    }

    @Test func codeBlockKeepsEmptyLineInTheMiddle() {
        var m = model("``` a\n``` |\n``` b")
        m.enter()
        #expect(m.debugMarkup == "``` a\n``` \n``` |\n``` b".replacingSpaceBeforeNewlines())
    }

    @Test func codeBlockIsLeftOnEmptyLastLine() {
        var m = model("``` code|")
        m.enter()
        #expect(m.debugMarkup == "``` code\n``` |")
        m.enter()
        #expect(m.debugMarkup == "``` code\n|")
    }

    @Test func codeBlockKeepsItsLanguage() {
        var m = model("```swift a|b")
        m.enter()
        #expect(m.debugMarkup == "```swift a\n```swift |b")
        m.apply(.undo)
        #expect(m.debugMarkup == "```swift a|b")
        m.apply(.redo)
        #expect(m.debugMarkup == "```swift a\n```swift |b")
    }

    @Test func replacingFromCodeIntoFormattedTextKeepsCodePlain() {
        var m = model("```swift a{b\nc<b>}|d</b><br><@Alice>")
        m.enter()
        #expect(m.debugMarkup == "```swift a\n```swift |d\n```swift Alice")
        m.apply(.undo)
        #expect(m.debugMarkup == "```swift a{b\nc<b>}|d</b><br><@Alice>")
    }

    @Test func emptyQuoteParagraphLeavesQuote() {
        var m = model("> quote\n> |")
        m.enter()
        #expect(m.debugMarkup == "> quote\n|")
    }

    @Test func carriesFormatsIntoNewEmptyParagraph() {
        var m = model("<b>bold|</b>")
        m.enter()
        m.type("x")
        #expect(m.debugMarkup == "<b>bold</b>\n<b>x|</b>")
    }
}

private extension String {
    /// Empty paragraphs render without a trailing space after their tokens.
    func replacingSpaceBeforeNewlines() -> String {
        split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.hasSuffix(" ") ? String($0.dropLast()) : String($0) }
            .joined(separator: "\n")
    }
}
