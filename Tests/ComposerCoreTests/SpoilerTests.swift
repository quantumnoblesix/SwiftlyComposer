import Testing
@testable import ComposerCore

@Suite struct SpoilerFormatTests {
    @Test func togglesLikeBold() {
        var m = model("a {secret}| b")
        #expect(m.actionState(for: .spoiler) == .enabled)
        m.apply(.spoiler)
        #expect(m.debugMarkup == "a <spoiler>{secret</spoiler>}| b")
        #expect(m.actionState(for: .spoiler) == .reversed)
        m.apply(.spoiler)
        #expect(m.debugMarkup == "a {secret}| b")
    }

    @Test func togglesAtTheCursor() {
        var m = model("a |")
        m.apply(.spoiler)
        m.type("b")
        m.apply(.spoiler)
        m.type("c")
        #expect(m.debugMarkup == "a <spoiler>b</spoiler>c|")
    }

    @Test func combinesWithOtherFormatsAndLinks() {
        var m = model("<b>{bold}|</b> <a href=\"https://x.org\">link</a>")
        m.apply(.spoiler)
        #expect(m.debugMarkup == "<spoiler><b>{bold</b></spoiler>}| <a href=\"https://x.org\">link</a>")
        m.apply(.italic)
        #expect(m.document.paragraphs[0].inlines.first?.style == TextStyle(formats: [.bold, .italic, .spoiler]))
    }

    @Test func mixedSelectionBecomesOneSpoilerWithItsReason() {
        var m = model("{a <spoiler reason=\"plot\">b</spoiler> <i>c</i>\nd}|")
        #expect(m.actionState(for: .spoiler) == .enabled)
        m.apply(.spoiler)
        #expect(m.debugMarkup == "<spoiler reason=\"plot\">{a b <i>c</i></spoiler>\n<spoiler reason=\"plot\">d}|</spoiler>")
        m.apply(.spoiler)
        #expect(m.debugMarkup == "{a b <i>c</i>\nd}|")
    }

    @Test func notAllowedInCode() {
        #expect(model("``` a|").actionState(for: .spoiler) == .disabled)
        #expect(model("<code>a|</code>").actionState(for: .spoiler) == .disabled)
        var m = model("<spoiler>{a}|</spoiler>")
        m.apply(.inlineCode)
        #expect(m.debugMarkup == "<code>{a}|</code>")
        var n = model("<spoiler reason=\"r\">{a}|</spoiler>")
        n.apply(.codeBlock)
        #expect(n.debugMarkup == "``` {a}|")
    }

    @Test func typingContinuesTheSpoilerWithItsReason() {
        var m = model("<spoiler reason=\"r\">ab|</spoiler>")
        m.type("c")
        #expect(m.debugMarkup == "<spoiler reason=\"r\">abc|</spoiler>")
    }

    @Test func splitsAndJoins() {
        var m = model("<spoiler reason=\"r\">a|b</spoiler>")
        m.enter()
        #expect(m.debugMarkup == "<spoiler reason=\"r\">a</spoiler>\n<spoiler reason=\"r\">|b</spoiler>")
        m.backspace()
        #expect(m.debugMarkup == "<spoiler reason=\"r\">a|b</spoiler>")
    }

    @Test func undoAndRedo() {
        var m = model("{a}|")
        m.apply(.spoiler)
        m.apply(.undo)
        #expect(m.debugMarkup == "{a}|")
        m.apply(.redo)
        #expect(m.debugMarkup == "<spoiler>{a}|</spoiler>")
    }

    @Test func slicesKeepTheSpoiler() {
        let doc = document("a <spoiler reason=\"r\">bcd</spoiler>")
        #expect(doc.slice(TextRange(start: 3, end: 5)).debugDescription == "<spoiler reason=\"r\">cd</spoiler>")
    }

    @Test func markersDoNotCountTowardsTheLimit() {
        var m = model("<spoiler>abc|</spoiler>")
        m.characterLimit = 4
        m.type("de")
        #expect(m.debugMarkup == "<spoiler>abcd|</spoiler>")
        #expect(m.characterCount == 4)
    }

    @Test func reasonNeedsASpoiler() {
        var style = TextStyle(formats: [.bold], spoilerReason: "r")
        #expect(style == TextStyle(formats: [.bold]))
        style.spoiler = Spoiler(reason: " two\nlines ")
        #expect(style.spoilerReason == "two lines")
        style.formats.remove(.spoiler)
        #expect(style == TextStyle(formats: [.bold]))
        #expect(Spoiler(reason: " ").reason == nil)
    }
}

/// A spoiler hides mentions and custom emoji too, or editing a message would reveal them.
@Suite struct SpoilerAtomTests {
    @Test func coversMentionsInTheSelection() {
        var m = model("{<@Alice> did it}|")
        m.apply(.spoiler)
        #expect(m.debugMarkup == "<spoiler>{<@Alice> did it}|</spoiler>")
        #expect(m.actionState(for: .spoiler) == .reversed)
        m.apply(.spoiler)
        #expect(m.debugMarkup == "{<@Alice> did it}|")
    }

    @Test func mentionAloneCanBeASpoiler() {
        var m = model("{<@Alice>}|")
        m.apply(.spoiler)
        #expect(m.debugMarkup == "<spoiler>{<@Alice>}|</spoiler>")
        #expect(m.actionState(for: .spoiler) == .reversed)
    }

    @Test func partlyHiddenSelectionIsNotActive() {
        #expect(model("{<@Alice><spoiler> did</spoiler>}|").actionState(for: .spoiler) == .enabled)
    }

    @Test func boldIgnoresMentions() {
        #expect(model("{<@Alice><b> did</b>}|").actionState(for: .bold) == .reversed)
    }

    @Test func mentionTypedInASpoilerStaysInIt() throws {
        var m = model("<spoiler reason=\"r\">by @al|</spoiler>")
        let suggestion = try #require(m.suggestionPattern)
        m.insertMention(Mention(kind: .user, url: nil, displayText: "Alice"), replacing: suggestion)
        m.type("x")
        #expect(m.debugMarkup == "<spoiler reason=\"r\">by <@Alice> x|</spoiler>")
    }

    @Test func roundTripsThroughHTMLAndMarkdown() {
        let html = "<span data-mx-spoiler><a href=\"https://matrix.to/#/@a:x.org\">Alice</a> <strong>did</strong> it</span>"
        let doc = Document(html: html, mentionDetector: MatrixMentionDetector())
        #expect(doc.debugDescription == "<spoiler><@Alice> <b>did</b> it</spoiler>")
        #expect(doc.messageHTML == html)
        #expect(Document(html: doc.html) == doc)
        #expect(doc.markdown == "||[Alice](https://matrix.to/#/@a:x.org) **did** it||")
        #expect(Document(markdown: doc.markdown, mentionDetector: MatrixMentionDetector()) == doc)
        #expect(doc.messageMarkdown == "||Alice **did** it||")
    }
}

@Suite struct SpoilerInterchangeTests {
    @Test func exportsMatrixHTML() {
        let doc = document("a <spoiler>b <i>c</i></spoiler> <spoiler reason=\"the <end>\">d</spoiler>")
        let html = "a <span data-mx-spoiler>b <em>c</em></span> <span data-mx-spoiler=\"the &lt;end&gt;\">d</span>"
        #expect(doc.messageHTML == html)
        #expect(doc.html == "<p>\(html)</p>")
    }

    @Test(arguments: [
        ("<span data-mx-spoiler>a</span>", "<spoiler>a</spoiler>"),
        ("<span data-mx-spoiler=\"\">a</span>", "<spoiler>a</spoiler>"),
        ("<span data-mx-spoiler=\"why\">a</span> b", "<spoiler reason=\"why\">a</spoiler> b"),
        ("<span data-mx-spoiler=\"why\">a <span data-mx-spoiler>b</span></span>", "<spoiler reason=\"why\">a b</spoiler>"),
        ("<span data-mx-spoiler><p>a</p><ul><li>b</li></ul></span>", "<spoiler>a</spoiler>\n- <spoiler>b</spoiler>"),
        ("<span data-mx-color=\"#ff0000\">a</span>", "a"),
    ])
    func importsHTML(html: String, expected: String) {
        #expect(Document(html: html).debugDescription == expected)
    }

    @Test(arguments: [
        "a <spoiler>b</spoiler> c",
        "<spoiler>b <i>c</i> <a href=\"https://x.org\">d</a></spoiler>",
        "<a href=\"https://x.org\">a</a><spoiler><a href=\"https://x.org\">b</a></spoiler>",
        "<spoiler reason=\"it's <b> & \"co\"\">b</spoiler><spoiler>c</spoiler>",
        "> - x<spoiler>y</spoiler>z\n> <spoiler>q</spoiler>",
        "<spoiler>a</spoiler><br><spoiler>b</spoiler>",
        "<spoiler><b>b</b></spoiler>y<spoiler>z</spoiler>",
        "<spoiler><s>b</s></spoiler><b>x</b>",
        "<spoiler><code>c</code></spoiler>",
        "<spoiler>a</spoiler>\n<spoiler reason=\"r\">b</spoiler>\nc",
    ])
    func roundTrips(markup: String) {
        let doc = document(markup)
        #expect(Document(html: doc.html) == doc, "\(doc.html)")
        #expect(Document(markdown: doc.markdown) == doc, "\(doc.markdown)")
    }

    @Test func writesMarkdown() {
        #expect(document("a <spoiler>b </spoiler>c").markdown == "a ||b|| c")
        let reason = document("<spoiler reason=\"why\">b</spoiler>")
        #expect(reason.markdown == "<span data-mx-spoiler=\"why\">b</span>")
        #expect(reason.messageMarkdown == "||b||")
    }

    @Test(arguments: [
        ("||a||", "<spoiler>a</spoiler>"),
        ("x||a **b** c||y", "x<spoiler>a <b>b</b> c</spoiler>y"),
        ("||a|| b ||c||", "<spoiler>a</spoiler> b <spoiler>c</spoiler>"),
        ("||a||b||c||", "<spoiler>a</spoiler>b<spoiler>c</spoiler>"),
        ("# ||a||", "h1. <spoiler>a</spoiler>"),
        ("||a\\\nb||", "<spoiler>a</spoiler><br><spoiler>b</spoiler>"),
        ("<span data-mx-spoiler=\"why\">a <span>b</span> c</span> d", "<spoiler reason=\"why\">a b c</spoiler> d"),
        ("<span data-mx-spoiler=\"why\">a\n\nb", "<spoiler reason=\"why\">a</spoiler>\nb"),
    ])
    func readsMarkdown(markdown: String, expected: String) {
        #expect(Document(markdown: markdown).debugDescription == expected)
    }

    @Test(arguments: [
        ("a || b || c", "a || b || c"),
        ("||a", "||a"),
        ("|| a ||", "|| a ||"),
        ("||||", "||||"),
        ("|||a|||", "|||a|||"),
        ("\\|\\|a\\|\\|", "||a||"),
        ("||a\nb||", "||a\nb||"),
    ])
    func pipesThatAreNotSpoilers(markdown: String, text: String) {
        #expect(Document(markdown: markdown) == Document(plainText: text))
    }

    @Test(arguments: ["`||a||`", "`a\\|b`", "```\n||a|| \\|\n```", "    \\|\\|"])
    func codeKeepsPipes(markdown: String) {
        let doc = Document(markdown: markdown)
        #expect(doc.plainText == markdown.filter { $0 != "`" }.trimmingWhitespace())
        #expect(Document(markdown: doc.markdown) == doc)
    }

    @Test func escapedPipesOutsideText() {
        #expect(Document(markdown: "[a](https://x.org/\\|b)").debugDescription == "<a href=\"https://x.org/|b\">a</a>")
        #expect(Document(markdown: "| a \\| b | `c\\|d` |\n|---|---|").plainText == "a | b | c|d")
    }

    @Test(arguments: ["||a||", "a || b", "a||b||c", "|", "||", "|||a|", "x|", "\\||a||", "a |b| ||"])
    func literalPipesRoundTrip(text: String) {
        let plain = Document(plainText: text)
        #expect(Document(markdown: plain.markdown) == plain, "\(plain.markdown)")
        for (before, after) in [("", ""), ("x|", "|y"), ("x||", "||y"), ("|", "|")] {
            let mixed = Document(paragraphs: [Paragraph(inlines: [
                .text(before, .plain), .text(text, TextStyle(formats: [.spoiler])), .text(after, .plain),
            ])])
            #expect(Document(markdown: mixed.markdown) == mixed, "\(mixed.markdown)")
        }
    }

    @Test func spacedPipesStayReadable() {
        #expect(Document(plainText: "if a || b").messageMarkdown == "if a || b")
    }
}

@Suite struct SpoilerAutoFormattingTests {
    @Test func convertsWhileTyping() {
        var m = ComposerModel()
        m.type("say ||two words|| x")
        #expect(m.debugMarkup == "say <spoiler>two words</spoiler> x|")
        m.apply(.undo)
    }

    @Test func undoRestoresMarkers() {
        var m = ComposerModel()
        m.type("||a||")
        #expect(m.document.paragraphs[0].inlines == [.text("a", TextStyle(formats: [.spoiler]))])
        m.apply(.undo)
        #expect(m.document == Document(plainText: "||a||"))
    }

    @Test func coversMentionsInside() {
        var m = ComposerModel()
        m.type("||")
        m.insertMention(Mention(kind: .user, url: nil, displayText: "Alice"))
        m.type("did||")
        #expect(m.debugMarkup == "<spoiler><@Alice> did|</spoiler>")
    }

    @Test(arguments: ["|a|", "a||b||", "|| a||", "||a ||", "||||"])
    func notConverted(typed: String) {
        var m = ComposerModel()
        m.type(typed)
        #expect(m.document == Document(plainText: typed))
    }

    @Test func canBeTurnedOffAndSkipsCode() {
        var m = ComposerModel()
        m.autoFormatting.remove(.spoiler)
        m.type("||a||")
        #expect(m.plainText == "||a||")
        var code = model("``` |")
        code.type("||a||")
        #expect(code.plainText == "||a||")
        var inline = model("<code>x|</code>")
        inline.type(" ||a||")
        #expect(inline.plainText == "x ||a||")
    }
}
