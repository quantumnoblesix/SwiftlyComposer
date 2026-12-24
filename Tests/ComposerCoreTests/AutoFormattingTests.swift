import Testing
@testable import ComposerCore

@Suite struct AutoFormattingBlockTests {
    @Test(arguments: ["-", "*", "+"])
    func bulletShortcuts(marker: String) {
        var m = ComposerModel()
        m.type("\(marker) item")
        #expect(m.debugMarkup == "- item|")
    }

    @Test func numberedShortcutKeepsStartNumber() {
        var m = ComposerModel()
        m.type("3. three")
        #expect(m.debugMarkup == "3. three|")
        var n = ComposerModel()
        n.type("1) one")
        #expect(n.debugMarkup == "1. one|")
    }

    @Test func quoteShortcut() {
        var m = model("- |")
        m.type("> hi")
        #expect(m.debugMarkup == "> - hi|")
    }

    @Test func markerInsideTextIsLeftAlone() {
        var m = model("a|")
        m.type(" - b")
        #expect(m.debugMarkup == "a - b|")
    }

    @Test func listShortcutInsideListIsTyped() {
        var m = model("- |")
        m.type("- x")
        #expect(m.document.paragraphs[0].containers == [.list(.unordered)])
        #expect(m.plainText == "- x")
    }

    @Test func codeFenceOnReturn() {
        var m = ComposerModel()
        m.type("```swift")
        m.enter()
        m.type("let x")
        #expect(m.debugMarkup == "```swift let x|")
        #expect(m.document.paragraphs[0].containers == [.codeBlock(language: "swift")])
    }

    @Test func codeFenceWithoutLanguage() {
        var m = ComposerModel()
        m.type("```")
        m.enter()
        #expect(m.document.paragraphs[0].containers == [.codeBlock()])
    }

    @Test func undoRestoresTypedMarkdown() {
        var m = ComposerModel()
        m.type("- ")
        #expect(m.document.paragraphs[0].containers == [.list(.unordered)])
        #expect(m.plainText == "")
        m.apply(.undo)
        #expect(m.document.paragraphs[0].containers == [])
        #expect(m.plainText == "- ")
    }

    @Test func canBeTurnedOff() {
        var m = ComposerModel()
        m.autoFormatting = []
        m.type("- **x**")
        #expect(m.plainText == "- **x**")
    }
}

@Suite struct AutoFormattingInlineTests {
    @Test(arguments: [
        ("**bold**", "<b>bold|</b>"),
        ("__bold__", "<b>bold|</b>"),
        ("*it*", "<i>it|</i>"),
        ("_it_", "<i>it|</i>"),
        ("~~gone~~", "<s>gone|</s>"),
        ("`code`", "<code>code|</code>"),
        ("say **two words**", "say <b>two words|</b>"),
    ])
    func shortcuts(typed: String, expected: String) {
        var m = ComposerModel()
        m.type(typed)
        #expect(m.debugMarkup == expected)
    }

    @Test func textAfterShortcutIsPlain() {
        var m = ComposerModel()
        m.type("**b** c")
        #expect(m.debugMarkup == "<b>b</b> c|")
    }

    @Test(arguments: ["snake_case_name", "2*3*4", "** spaced**", "a **b **", "**b*", "~single~"])
    func notConverted(typed: String) {
        var m = ComposerModel()
        m.type(typed)
        #expect(m.plainText == typed)
    }

    @Test func notInsideInlineCode() {
        var m = model("<code>a *b|</code>")
        m.type("*")
        #expect(m.plainText == "a *b*")
    }

    @Test func notInCodeBlock() {
        var m = model("``` |")
        m.type("**x**")
        #expect(m.plainText == "**x**")
    }

    @Test func undoRestoresMarkers() {
        var m = ComposerModel()
        m.type("**b**")
        m.apply(.undo)
        #expect(m.plainText == "**b**")
    }

    @Test func onlySelectedShortcuts() {
        var m = ComposerModel()
        m.autoFormatting = .blocks
        m.type("- **b**")
        #expect(m.debugMarkup == "- **b**|")
    }
}
