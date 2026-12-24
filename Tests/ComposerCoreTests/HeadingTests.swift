import Testing
@testable import ComposerCore

@Suite struct HeadingTests {
    @Test(arguments: 1...6)
    func togglesEachLevel(level: Int) {
        let action = ComposerAction.heading(level: level)
        #expect(action.headingLevel == level)
        var m = model("Ti|tle")
        #expect(m.actionState(for: action) == .enabled)
        m.apply(action)
        #expect(m.debugMarkup == "h\(level). Ti|tle")
        #expect(m.actionState(for: action) == .reversed)
        m.apply(action)
        #expect(m.debugMarkup == "Ti|tle")
    }

    @Test func levelsOutsideTheRangeAreClamped() {
        #expect(ComposerAction.heading(level: 0) == .heading1)
        #expect(ComposerAction.heading(level: 9) == .heading6)
        #expect(Paragraph(headingLevel: 9).headingLevel == 6)
        #expect(ComposerAction.bold.headingLevel == nil)
    }

    @Test func mixedSelectionTakesTheLevel() {
        var m = model("h1. {a\n- b\n> h2. c}|")
        #expect(m.actionState(for: .heading2) == .enabled)
        m.apply(.heading2)
        #expect(m.debugMarkup == "h2. {a\n- h2. b\n> h2. c}|")
        m.apply(.heading2)
        #expect(m.debugMarkup == "{a\n- b\n> c}|")
    }

    @Test func codeCannotBeAHeading() {
        #expect(model("{a\n``` b}|").actionState(for: .heading1) == .disabled)
        var m = model("h1. a|")
        m.apply(.codeBlock)
        #expect(m.debugMarkup == "``` a|")
        m.apply(.codeBlock)
        #expect(m.debugMarkup == "a|")
        var paragraph = Paragraph(containers: [.codeBlock()], headingLevel: 1)
        #expect(paragraph.headingLevel == nil)
        paragraph.headingLevel = 2
        #expect(paragraph.headingLevel == nil)
        paragraph.containers = []
        paragraph.headingLevel = 2
        #expect(paragraph.headingLevel == 2)
        paragraph.containers = [.codeBlock()]
        #expect(paragraph.headingLevel == nil)
    }

    @Test func blocksAreToggledAroundAHeading() {
        var m = model("h2. a|")
        m.apply(.quote)
        #expect(m.debugMarkup == "> h2. a|")
        m.apply(.unorderedList)
        #expect(m.debugMarkup == "> - h2. a|")
    }

    @Test func returnAtTheEndStartsANormalParagraph() {
        var m = model("> h1. Title|")
        m.enter()
        m.type("x")
        #expect(m.debugMarkup == "> h1. Title\n> x|")
    }

    @Test func returnInTheMiddleSplitsTheHeading() {
        var m = model("h1. Ti|tle")
        m.enter()
        #expect(m.debugMarkup == "h1. Ti\nh1. |tle")
    }

    @Test func returnAtTheStartAddsANormalParagraphAbove() {
        var m = model("h1. |Title")
        m.enter()
        #expect(m.debugMarkup == "\nh1. |Title")
    }

    @Test func returnInAnEmptyHeadingTurnsItIntoAParagraph() {
        var m = model("- h1. |")
        m.enter()
        #expect(m.debugMarkup == "- |")
        m.enter()
        #expect(m.debugMarkup == "|")
    }

    @Test func pastedLinesSplitLikeReturn() {
        var m = model("h1. Title|")
        m.replaceText(" x\ny")
        #expect(m.debugMarkup == "h1. Title x\ny|")
    }

    @Test func backspaceAtTheStartTurnsItIntoAParagraph() {
        var m = model("a\n- h3. |b")
        m.backspace()
        #expect(m.debugMarkup == "a\n- |b")
        m.backspace()
        #expect(m.debugMarkup == "a\n|b")
        m.backspace()
        #expect(m.debugMarkup == "a|b")
        m.apply(.undo)
        m.apply(.undo)
        m.apply(.undo)
        #expect(m.debugMarkup == "a\n- h3. |b")
    }

    @Test func joiningKeepsTheFirstParagraphsKind() {
        var m = model("h1. a|\nb")
        m.delete()
        #expect(m.debugMarkup == "h1. a|b")
        var n = model("a|\nh1. b")
        n.delete()
        #expect(n.debugMarkup == "a|b")
        var code = model("``` a|\nh1. b")
        code.delete()
        #expect(code.debugMarkup == "``` a|b")
    }

    @Test func undoAndRedo() {
        var m = model("a|")
        m.apply(.heading1)
        m.apply(.undo)
        #expect(m.debugMarkup == "a|")
        m.apply(.redo)
        #expect(m.debugMarkup == "h1. a|")
    }

    @Test func slices() {
        let doc = document("h1. Title\ntext")
        #expect(doc.slice(TextRange(start: 0, end: 5)).debugDescription == "Title")
        #expect(doc.slice(TextRange(start: 2, end: 8)).debugDescription == "h1. tle\nte")
    }

    @Test func markersDoNotCountTowardsTheLimit() {
        var m = model("h1. ab|")
        m.characterLimit = 3
        #expect(m.characterCount == 2)
        m.type("cd")
        #expect(m.debugMarkup == "h1. abc|")
        m.enter()
        #expect(m.debugMarkup == "h1. abc|")
    }
}

@Suite struct HeadingPasteTests {
    @Test(arguments: [
        ("|", "h1. T", "h1. T|"),
        ("> |", "h1. T", "> h1. T|"),
        ("a|b", "h1. T", "aT|b"),
        ("|b", "h1. T", "T|b"),
        ("a|", "h1. T\nx", "aT\nx|"),
        ("|", "h1. T\nx", "h1. T\nx|"),
        ("- |", "x\nh2. T\ny", "- x\n- h2. T\n- y|"),
        ("h1. |", "x\ny", "h1. x\ny|"),
        ("h1. a|b", "x\ny", "h1. ax\ny|b"),
        ("{old}|", "h1. T", "h1. T|"),
        ("``` a|", "h1. T", "``` aT|"),
    ])
    func pastes(before: String, pasted: String, after: String) {
        var m = model(before)
        m.insert(document(pasted))
        #expect(m.debugMarkup == after)
    }

    @Test func truncatedPasteKeepsTheHeading() {
        var m = ComposerModel()
        m.characterLimit = 3
        m.insert(document("h1. Title\nx"))
        #expect(m.debugMarkup == "h1. Tit|")
    }

    @Test func undoneAsOneStep() {
        var m = model("|")
        m.insert(document("h1. T"))
        m.apply(.undo)
        #expect(m.debugMarkup == "|")
    }
}

@Suite struct HeadingInterchangeTests {
    @Test func exports() {
        let doc = document("a\nh1. T <i>x</i>\nb\n> h2. Q\n- h3. L")
        #expect(doc.messageHTML == "a<h1>T <em>x</em></h1>b<blockquote><h2>Q</h2></blockquote><ul><li><h3>L</h3></li></ul>")
        #expect(doc.html == "<p>a</p><h1>T <em>x</em></h1><p>b</p><blockquote><h2>Q</h2></blockquote><ul><li><h3>L</h3></li></ul>")
        #expect(doc.markdown == "a\n# T *x*\nb\n\n> ## Q\n\n- ### L")
    }

    @Test(arguments: [
        "h1. a\nh2. b\nh3. c\nh4. d\nh5. e\nh6. f",
        "h1. a\nh1. b\ntext",
        "> h2. a\n> b\n> - h3. c\n> - - d",
        "1. h1. a\n1. - b\n1. c",
        "h1. a<br># b",
        "h1. a #",
        "h1. #",
        "h1. a ##\nx",
        "h2. <code>a #</code>",
        "h2. 1. Intro",
        "h2. \nafter",
        "> h2. \n> x",
        "a\nh1. <b>x</b> y",
        "h1. a\n``` code\nh1. b",
        "h1. a\n> q",
        "h1. a\\",
    ])
    func roundTrips(markup: String) {
        let doc = document(markup)
        #expect(Document(html: doc.html) == doc, "\(doc.html)")
        #expect(Document(html: doc.messageHTML).paragraphs.map(\.headingLevel) == doc.paragraphs.map(\.headingLevel))
        #expect(Document(markdown: doc.markdown) == doc, "\(doc.markdown)")
    }

    @Test func imports() {
        #expect(Document(html: "<h2>a</h2>b<blockquote><h1>c</h1>d</blockquote>").debugDescription == "h2. a\nb\n> h1. c\n> d")
        #expect(Document(html: "<h1>a<p>b</p>").debugDescription == "h1. a\nb")
        #expect(Document(markdown: "Title\n===\nx\n\n> ## q").debugDescription == "h1. Title\nx\n> h2. q")
        #expect(Document(markdown: "####### no\n#no").debugDescription == "####### no\n#no")
    }

    @Test func literalHashesAreNotHeadings() {
        let doc = Document(plainText: "# a\n###### b\n#c")
        #expect(Document(markdown: doc.markdown) == doc)
        #expect(Document(html: doc.html) == doc)
    }
}

@Suite struct HeadingAutoFormattingTests {
    @Test(arguments: 1...6)
    func converts(level: Int) {
        var m = ComposerModel()
        m.type(String(repeating: "#", count: level) + " Title")
        #expect(m.debugMarkup == "h\(level). Title|")
    }

    @Test func undoRestoresTheMarker() {
        var m = ComposerModel()
        m.type("## ")
        #expect(m.debugMarkup == "h2. |")
        m.apply(.undo)
        #expect(m.document == Document(plainText: "## "))
    }

    @Test(arguments: ["####### x", "a # x", "#room x"])
    func notConverted(typed: String) {
        var m = ComposerModel()
        m.type(typed)
        #expect(m.document == Document(plainText: typed))
    }

    @Test func worksInBlocksButNotCodeAndCanBeTurnedOff() {
        var quote = model("> |")
        quote.type("# x")
        #expect(quote.debugMarkup == "> h1. x|")
        var code = model("``` |")
        code.type("# x")
        #expect(code.debugMarkup == "``` # x|")
        var off = ComposerModel()
        off.autoFormatting.remove(.heading)
        off.type("# x")
        #expect(off.document == Document(plainText: "# x"))
    }

    @Test func headingShortcutChangesTheLevel() {
        var m = model("h1. |a")
        m.type("### ")
        #expect(m.debugMarkup == "h3. |a")
    }

    /// In Markdown, `# 1. Intro` is a heading with that text.
    @Test(arguments: ["1. Intro", "- x", "> x"])
    func otherBlockShortcutsAreTextInAHeading(typed: String) {
        var m = model("h1. |")
        m.type(typed)
        #expect(m.document.paragraphs == [Paragraph(headingLevel: 1, inlines: [.text(typed, .plain)])])
    }

    @Test func codeFenceIsTextInAHeading() {
        var m = model("h1. |")
        m.type("```")
        m.enter()
        #expect(m.document.paragraphs.count == 2)
        #expect(m.document.paragraphs[0].headingLevel == 1)
    }

    @Test func roomSuggestionStillWorks() {
        var m = ComposerModel()
        m.type("#")
        #expect(m.suggestionPattern?.key == .hash)
        m.type("ge")
        #expect(m.suggestionPattern?.text == "ge")
        var n = ComposerModel()
        n.type("##")
        #expect(n.suggestionPattern == nil)
        n.type(" ")
        #expect(n.debugMarkup == "h2. |")
        #expect(n.suggestionPattern == nil)
        n.type("#")
        #expect(n.suggestionPattern?.key == .hash)
    }

    @Test func customPrefixOfHashesWins() {
        var m = ComposerModel()
        m.customSuggestionPatterns = ["##"]
        m.type("##")
        #expect(m.suggestionPattern?.key == .custom("##"))
    }
}
