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

    @Test func reportsBeingOverTheLimit() {
        var m = ComposerModel()
        #expect(!m.isOverCharacterLimit)
        m.characterLimit = 3
        m.setContent(Document(plainText: "abc"))
        #expect(!m.isOverCharacterLimit)
        m.setContent(Document(plainText: "abcdef"))
        #expect(m.plainText == "abcdef")
        #expect(m.isOverCharacterLimit)
        m.backspace()
        #expect(m.plainText == "abcde")
        m.type("x")
        #expect(m.plainText == "abcde")
    }

    // MARK: Rich paste

    @Test func richPasteOfParagraphsIsTruncated() {
        var m = ComposerModel()
        m.characterLimit = 10
        m.insert(Document(html: "<p>first <b>paragraph</b></p><p>second paragraph</p>"))
        #expect(m.debugMarkup == "first <b>para|</b>")
        #expect(m.characterCount == 10)
    }

    @Test func richPasteOfOneParagraphIsTruncated() {
        var m = model("ab|")
        m.characterLimit = 10
        m.insert(Document(html: "one <b>bold</b> paragraph"))
        #expect(m.debugMarkup == "abone <b>bold|</b>")
        #expect(m.characterCount == 10)
    }

    @Test func richPasteCountsParagraphBreaksAndTextAfterTheCursor() {
        var m = model("a|z")
        m.characterLimit = 7
        m.insert(Document(html: "<p>b</p><ul><li>c</li><li>def</li></ul>"))
        #expect(m.debugMarkup == "ab\n- c\n- d|z")
        #expect(m.characterCount == 7)
    }

    @Test func richPasteCountsTheBreakBeforeABlock() {
        let list = Document(html: "<ul><li>cdef</li></ul>")
        var m = model("ab|")
        m.characterLimit = 5
        m.insert(list)
        #expect(m.debugMarkup == "ab\n- cd|")

        m = model("|")
        m.characterLimit = 3
        m.insert(list)
        #expect(m.debugMarkup == "- cde|")

        // Room for the break alone would only leave an empty item.
        m = model("ab|")
        m.characterLimit = 3
        #expect(m.insert(list).textUpdate == .keep)
        #expect(m.debugMarkup == "ab|")
    }

    @Test func richPasteUsesTheRoomOfTheSelection() {
        var m = model("a{bcd\ne}|f")
        m.characterLimit = 7
        m.insert(Document(html: "<i>123456789</i>"))
        #expect(m.debugMarkup == "a<i>12345</i>|f")
    }

    @Test func richPasteWithoutRoomChangesNothing() {
        var m = ComposerModel()
        m.characterLimit = 2
        m.type("abc")
        #expect(m.insert(Document(html: "<p>x</p><p>y</p>")).textUpdate == .keep)
        m.apply(.undo)
        #expect(m.plainText == "")
    }

    @Test func richPasteCountsGraphemes() {
        var m = ComposerModel()
        m.characterLimit = 3
        m.insert(Document(html: "<b>👨‍👩‍👧e\u{301}</b>🇮🇹👍"))
        #expect(m.debugMarkup == "<b>👨‍👩‍👧e\u{301}</b>🇮🇹|")
        #expect(m.characterCount == 3)
    }

    @Test func richPasteStopsBeforeAMentionThatDoesNotFit() {
        for markup in ["|", "``` |"] {
            var m = model(markup)
            m.characterLimit = 7
            m.insert(document("hi <@Alice> x"))
            #expect(m.plainText == "hi ")
            m = model(markup)
            m.characterLimit = 8
            m.insert(document("hi <@Alice> x"))
            #expect(m.plainText == "hi Alice")
        }
    }

    @Test func richPasteIntoCodeBlockIsTruncated() {
        var m = model("```swift a|")
        m.characterLimit = 4
        m.insert(Document(html: "<ul><li>b</li><li>cd</li></ul>"))
        #expect(m.debugMarkup == "```swift ab\n```swift c|")
    }

    // MARK: Enter

    @Test func enterStopsAtTheLimit() {
        var m = model("ab|")
        m.characterLimit = 3
        m.enter()
        #expect(m.debugMarkup == "ab\n|")
        #expect(m.enter().textUpdate == .keep)
        #expect(m.debugMarkup == "ab\n|")
        m.apply(.undo)
        #expect(m.debugMarkup == "ab|")
    }

    @Test func enterWithoutRoomKeepsRedoAndToggledFormats() {
        var m = model("ab|")
        m.characterLimit = 2
        m.apply(.bold)
        m.enter()
        #expect(m.actionState(for: .bold) == .reversed)
        m.backspace()
        m.apply(.undo)
        m.enter()
        #expect(m.actionState(for: .redo) == .enabled)
    }

    @Test func enterReplacesTheSelectionAtTheLimit() {
        var m = model("a{b}|c")
        m.characterLimit = 3
        m.enter()
        #expect(m.debugMarkup == "a\n|c")
        m = model("a{b}|cd")
        m.characterLimit = 2
        m.enter()
        #expect(m.debugMarkup == "a|cd")
        m.apply(.undo)
        #expect(m.debugMarkup == "a{b}|cd")
    }

    @Test func enterLeavesBlocksAndConvertsFencesAtTheLimit() {
        var m = model("- a\n- |")
        m.characterLimit = 2
        m.enter()
        #expect(m.debugMarkup == "- a\n|")
        m = ComposerModel(document: Document(plainText: "```swift"))
        m.characterLimit = 8
        m.enter()
        #expect(m.debugMarkup == "```swift |")
    }

    // MARK: Links

    @Test func linkTextIsTruncated() {
        var m = model("ab|")
        m.characterLimit = 5
        m.setLink("https://x.org", text: "cdefg")
        #expect(m.debugMarkup == "ab<a href=\"https://x.org\">cde|</a>")
        m = model("ab|")
        m.characterLimit = 2
        #expect(m.setLink("https://x.org", text: "c").textUpdate == .keep)
        #expect(m.debugMarkup == "ab|")
    }

    @Test func editingALinkOverTheLimitKeepsAsMuchTextAsItHad() {
        var m = model("<a href=\"https://x.org\">li|nk</a> and more")
        m.characterLimit = 3
        m.setLink("https://y.org", text: "link")
        #expect(m.debugMarkup == "<a href=\"https://y.org\">link</a>| and more")
        m.setLink("https://y.org", text: "longer")
        #expect(m.debugMarkup == "<a href=\"https://y.org\">long</a>| and more")
    }

    // MARK: Mentions

    @Test func mentionMayExceedTheLimitWithoutItsSpace() {
        let alice = Mention(kind: .user, url: nil, displayText: "Alice")
        var m = model("hi @al|")
        m.characterLimit = 6
        m.insertMention(alice, replacing: m.suggestionPattern)
        #expect(m.debugMarkup == "hi <@Alice>|")
        #expect(m.isOverCharacterLimit)

        m = model("hi @al|")
        m.characterLimit = 8
        m.insertMention(alice, replacing: m.suggestionPattern)
        #expect(m.debugMarkup == "hi <@Alice>|")
        #expect(!m.isOverCharacterLimit)

        m = model("hi @al|")
        m.characterLimit = 9
        m.insertMention(alice, replacing: m.suggestionPattern)
        #expect(m.debugMarkup == "hi <@Alice> |")
    }
}

@Suite struct AttachmentCharacterTests {
    @Test func isStrippedFromReplacedText() {
        var m = ComposerModel()
        m.replaceText("a\u{FFFC}b")
        #expect(m.debugMarkup == "ab|")
        #expect(m.content.html == "ab")
        // A combining character after it makes them one grapheme.
        m.replaceText("\u{FFFC}\u{FE0F}c")
        #expect(!m.document.renderedText.unicodeScalars.contains("\u{FFFC}"))
    }

    @Test func aloneInsertsNothing() {
        var m = model("a|")
        #expect(m.replaceText("\u{FFFC}").textUpdate == .keep)
        #expect(m.actionState(for: .undo) == .disabled)
        m = model("a{b}|")
        m.replaceText("\u{FFFC}")
        #expect(m.debugMarkup == "a|")
    }

    @Test func doesNotUseUpTheCharacterLimit() {
        var m = ComposerModel()
        m.characterLimit = 2
        m.replaceText("\u{FFFC}a\u{FFFC}b")
        #expect(m.plainText == "ab")
    }

    @Test func isStrippedFromDocumentsAndFragments() {
        #expect(Document(plainText: "a\u{FFFC}b").plainText == "ab")
        var m = model("x|")
        m.insert(Document(paragraphs: [Paragraph(inlines: [.text("a\u{FFFC}b", .plain)])]))
        #expect(m.debugMarkup == "xab|")
    }

    @Test func isStrippedFromLinkTextAndMentionNames() {
        var m = ComposerModel()
        #expect(m.setLink("x.org", text: "\u{FFFC}").textUpdate == .keep)
        m.setLink("x.org", text: "a\u{FFFC}b")
        #expect(m.debugMarkup == "<a href=\"https://x.org\">ab|</a>")
        m = ComposerModel()
        m.insertMention(Mention(kind: .user, url: nil, displayText: "Al\u{FFFC}ice"))
        #expect(m.debugMarkup == "<@Alice> |")
        #expect(m.document.renderedText == "\u{FFFC} ")
    }
}
