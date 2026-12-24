import Testing
@testable import ComposerCore

@Suite struct DebugMarkupTests {
    @Test(arguments: [
        "|",
        "hello|",
        "he<b>{llo}|</b>",
        "<b>bold <i>both</i></b> plain|",
        "<a href=\"https://example.org\">link|</a>",
        "line<br>break|",
        "<@Alice> hi|",
        "- one\n- - nested\n1. numbered|",
        "> - quoted item|",
        "``` let x = 1\n``` |",
        "```swift let x = 1\n```swift |\n> ```c++ y",
        "first\n\nthird|",
        "h1. Title|\n> - h6. quoted\nh7. text",
        "a <spoiler>b <b>c</b> <@Alice></spoiler> <spoiler reason=\"a > b\">{d}|</spoiler>",
        "<:party:> <:3 |",
    ])
    func roundTrips(markup: String) {
        #expect(model(markup).debugMarkup == markup)
    }

    @Test func offsetsCountUTF16AndSeparators() {
        let m = model("a👍\n{b}|")
        // "a" (1) + "👍" (2) + "\n" (1) = 4
        #expect(m.selection == TextRange(start: 4, end: 5))
        #expect(m.document.length == 5)
    }
}
