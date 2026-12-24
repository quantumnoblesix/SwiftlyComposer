import Testing
@testable import ComposerCore

private let party = CustomEmoji(shortcode: "party", url: "mxc://x.org/party")

@Suite struct CustomEmojiTests {
    @Test func isOneCharacterOfRenderedTextAndAShortcodeInPlainText() {
        let doc = document("a<:party:>b")
        #expect(doc.renderedText == "a\u{FFFC}b")
        #expect(doc.plainText == "a:party:b")
        #expect(doc.length == 3)
    }

    @Test func shortcodeIsNormalised() {
        #expect(CustomEmoji(shortcode: ":party:", url: "u") == CustomEmoji(shortcode: "party", url: "u"))
        #expect(party.plainText == ":party:")
        #expect(CustomEmoji(shortcode: "a\n\u{FFFC}b", url: "u").shortcode == "a b")
        #expect(CustomEmoji(shortcode: "::", url: "u").shortcode == "emoji")
    }

    @Test func insertsAtTheCursorWithoutASpace() {
        var m = model("a|b")
        m.insertCustomEmoji(party)
        m.insertCustomEmoji(party)
        #expect(m.document.paragraphs[0].inlines == [
            .text("a", .plain), .customEmoji(party), .customEmoji(party), .text("b", .plain),
        ])
        #expect(m.selection == .cursor(3))
    }

    @Test func replacesASuggestionAndAddsASpace() throws {
        var m = model("hi :par|")
        let suggestion = try #require(m.suggestionPattern)
        #expect(suggestion.key == .colon)
        m.insertCustomEmoji(party, replacing: suggestion)
        #expect(m.debugMarkup == "hi <:party:> |")
        #expect(m.suggestionPattern == nil)
        m.apply(.undo)
        #expect(m.debugMarkup == "hi :par|")
        m.apply(.redo)
        #expect(m.debugMarkup == "hi <:party:> |")
    }

    @Test func reusesAFollowingSpace() throws {
        var m = model(":par| x")
        let suggestion = try #require(m.suggestionPattern)
        m.insertCustomEmoji(party, replacing: suggestion)
        #expect(m.debugMarkup == "<:party:> |x")
    }

    @Test func replacesTheSelection() {
        var m = model("a{b\nc}|d")
        m.insertCustomEmoji(party)
        #expect(m.debugMarkup == "a<:party:>|d")
    }

    @Test func isTextInCode() {
        var m = model("``` a|")
        m.insertCustomEmoji(party)
        #expect(m.debugMarkup == "``` a:party:|")
        var n = model("a<:party:>b|")
        n.apply(.codeBlock)
        #expect(n.debugMarkup == "``` a:party:b|")
    }

    @Test func staysInTheSpoilerItIsTypedIn() throws {
        var m = model("<spoiler>a :par|</spoiler>")
        let suggestion = try #require(m.suggestionPattern)
        m.insertCustomEmoji(party, replacing: suggestion)
        #expect(m.debugMarkup == "<spoiler>a <:party:> |</spoiler>")
    }

    @Test func countsAsItsShortcode() {
        var m = model("ab|")
        m.characterLimit = 10
        m.insertCustomEmoji(party)
        #expect(m.characterCount == 9)
        m.type("cd")
        #expect(m.debugMarkup == "ab<:party:>c|")
        #expect(!m.isOverCharacterLimit)
    }

    @Test func mayExceedTheLimitWithoutItsSpace() throws {
        var m = model(":p|")
        m.characterLimit = 4
        let suggestion = try #require(m.suggestionPattern)
        m.insertCustomEmoji(party, replacing: suggestion)
        #expect(m.debugMarkup == "<:party:>|")
        #expect(m.isOverCharacterLimit)
    }

    @Test func truncatedPasteStopsBeforeAnEmojiThatDoesNotFit() {
        var m = ComposerModel()
        m.characterLimit = 5
        m.insert(document("ab<:party:>c"))
        #expect(m.debugMarkup == "ab|")
    }

    @Test func deletesSplitsAndSlicesAsAUnit() {
        var m = model("a<:party:>|b")
        m.enter()
        #expect(m.debugMarkup == "a<:party:>\n|b")
        m.backspace()
        m.backspace()
        #expect(m.debugMarkup == "a|b")
        #expect(document("a<:party:>b").slice(TextRange(start: 1, end: 2)).debugDescription == "<:party:>")
    }

    @Test func togglingFormatsLeavesItAlone() {
        var m = model("{a<:party:>b}|")
        m.apply(.bold)
        #expect(m.debugMarkup == "<b>{a</b><:party:><b>b}|</b>")
        #expect(m.actionState(for: .bold) == .reversed)
        #expect(m.linkAction == .disabled)
        #expect(m.mentionsState == MentionsState())
    }
}

@Suite struct CustomEmojiInterchangeTests {
    @Test func exports() {
        let titled = CustomEmoji(shortcode: "wave", url: "mxc://x.org/w?a=1&b", title: "Hello \"you\"")
        let doc = Document(paragraphs: [Paragraph(inlines: [.customEmoji(party), .text(" ", .plain), .customEmoji(titled)])])
        let html = "<img data-mx-emoticon src=\"mxc://x.org/party\" alt=\":party:\" title=\":party:\" height=\"32\" />"
            + " <img data-mx-emoticon src=\"mxc://x.org/w?a=1&amp;b\" alt=\":wave:\" title=\"Hello &quot;you&quot;\" height=\"32\" />"
        #expect(doc.messageHTML == html)
        #expect(doc.html == "<p>\(html)</p>")
        #expect(doc.messageMarkdown == ":party: :wave:")
        #expect(Document(html: doc.html) == doc)
        #expect(Document(markdown: doc.markdown) == doc)
    }

    @Test(arguments: [
        ("<img data-mx-emoticon src=\"mxc://a/b\" alt=\":x:\" title=\":x:\" height=\"32\">", CustomEmoji(shortcode: "x", url: "mxc://a/b")),
        ("<img src='mxc://a/b' alt='x' data-mx-emoticon=''>", CustomEmoji(shortcode: "x", url: "mxc://a/b")),
        ("<img data-mx-emoticon src=\"mxc://a/b\" title=\"X y\">", CustomEmoji(shortcode: "X y", url: "mxc://a/b", title: "X y")),
        ("<img data-mx-emoticon src=\"mxc://a/b\">", CustomEmoji(shortcode: "emoji", url: "mxc://a/b")),
    ])
    func imports(html: String, emoji: CustomEmoji) {
        #expect(Document(html: html).paragraphs == [Paragraph(inlines: [.customEmoji(emoji)])])
        #expect(Document(markdown: "a " + html).paragraphs == [Paragraph(inlines: [.text("a ", .plain), .customEmoji(emoji)])])
    }

    @Test func ignoresOtherImages() {
        #expect(Document(html: "a<img src=\"mxc://a/b\" alt=\":x:\">b").debugDescription == "ab")
        #expect(Document(markdown: "a<img src=\"mxc://a/b\" alt=\":x:\">b").debugDescription == "ab")
    }

    @Test func becomesTextWhereAnImageCannotBe() {
        #expect(Document(html: "a <img data-mx-emoticon alt=\":x:\">").debugDescription == "a :x:")
        #expect(Document(html: "<pre>a <img data-mx-emoticon src=\"mxc://a/b\" alt=\":x:\"></pre>").debugDescription == "``` a :x:")
        #expect(Document(html: "<mx-reply><img data-mx-emoticon src=\"mxc://a/b\" alt=\":x:\"></mx-reply>b").debugDescription == "b")
    }

    @Test(arguments: [
        "a <:party:> b",
        "<:party:>",
        "<:party:><:party:>",
        "<:party:>\nb <b>c</b>",
        "<:party:>\n<:party:>\nb <b>c</b>",
        "a\n<:party:>\nb <b>c</b>",
        "<:party:>\nh1. b",
        "- <:party:>\n- - <b>x</b>\n- y",
        "> <:party:>\n> <b>x</b>",
        "<:party:><br><b>x</b>",
        "h1. <:party:> x",
        "<b>a</b><:party:><b>b</b>",
        "<spoiler>a <:party:></spoiler>",
        "<spoiler><:party:></spoiler>",
        "<spoiler reason=\"r\"><:party:></spoiler>\n<b>x</b>",
    ])
    func roundTrips(markup: String) {
        let doc = document(markup)
        #expect(Document(html: doc.html) == doc, "\(doc.html)")
        #expect(Document(markdown: doc.markdown) == doc, "\(doc.markdown)")
    }
}
