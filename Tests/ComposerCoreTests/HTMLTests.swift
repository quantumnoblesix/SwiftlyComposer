import Testing
@testable import ComposerCore

/// Parses debug markup into a document (the selection is ignored).
func document(_ markup: String) -> Document {
    DebugMarkup.parse(markup).0
}

@Suite struct HTMLExportTests {
    @Test func emptyDocumentIsEmptyString() {
        #expect(Document().html == "")
        #expect(Document().messageHTML == "")
    }

    @Test func paragraphsAndInlineFormats() {
        let doc = document("a <b>bold <i>both</i></b> <u>u</u> <s>s</s> <code>x < y</code>\nsecond")
        #expect(doc.html == "<p>a <strong>bold <em>both</em></strong> <u>u</u> <del>s</del> <code>x &lt; y</code></p><p>second</p>")
    }

    @Test func escapesTextAndAttributes() {
        var m = ComposerModel()
        m.replaceText("1 < 2 & \"q\"")
        #expect(m.html == "<p>1 &lt; 2 &amp; \"q\"</p>")
        let link = document("<a href=\"https://x.org/?a=1&b=\"2\"\">l</a>")
        #expect(link.html == "<p><a href=\"https://x.org/?a=1&amp;b=&quot;2&quot;\">l</a></p>")
    }

    @Test func lineBreaksStayInsideFormatting() {
        #expect(document("<b>a<br>b</b>").html == "<p><strong>a<br />b</strong></p>")
    }

    @Test func nestedListsWithStart() {
        let doc = document("3. three\n3. - nested\n3. four\n- bullet")
        #expect(doc.html == "<ol start=\"3\"><li>three<ul><li>nested</li></ul></li><li>four</li></ol><ul><li>bullet</li></ul>")
    }

    @Test func quoteAndCodeBlock() {
        let doc = document("> a\n> - b\n``` let x = 1 < 2\n``` ")
        #expect(doc.html == "<blockquote><p>a</p><ul><li>b</li></ul></blockquote><pre><code>let x = 1 &lt; 2\n\n</code></pre>")
    }

    @Test func codeBlockLanguage() {
        let doc = document("```swift let x\n```swift let y\n``` z")
        #expect(doc.html == "<pre><code class=\"language-swift\">let x\nlet y</code></pre><pre><code>z</code></pre>")
        #expect(doc.messageHTML == doc.html)
    }

    @Test func codeBlockLanguageIsEscapedOrLeftOut() {
        func html(_ language: String) -> String {
            Document(paragraphs: [Paragraph(containers: [.codeBlock(language: language)], inlines: [.text("x", .plain)])]).messageHTML
        }
        #expect(html("a\"<b>&") == "<pre><code class=\"language-a&quot;&lt;b&gt;&amp;\">x</code></pre>")
        for language in ["", "a b", "a`b", "a\u{FFFC}"] {
            #expect(html(language) == "<pre><code>x</code></pre>")
        }
    }

    @Test func messageFlavorJoinsTopLevelParagraphs() {
        let doc = document("one\n\nthree\n- item\nafter")
        #expect(doc.messageHTML == "one<br /><br />three<ul><li>item</li></ul>after")
    }

    @Test func mentions() {
        let doc = Document(paragraphs: [Paragraph(inlines: [
            .mention(Mention(kind: .user, url: "https://matrix.to/#/@alice:example.org", displayText: "Alice")),
            .text(" and ", .plain),
            .mention(Mention(kind: .atRoom, url: nil, displayText: "@room")),
        ])])
        #expect(doc.html == "<p><a href=\"https://matrix.to/#/@alice:example.org\" data-mention-type=\"user\" contenteditable=\"false\">Alice</a> and <a href=\"#\" data-mention-type=\"at-room\" contenteditable=\"false\">@room</a></p>")
        #expect(doc.messageHTML == "<a href=\"https://matrix.to/#/@alice:example.org\">Alice</a> and @room")
        #expect(Document(html: doc.html) == doc)
    }
}

@Suite struct HTMLImportTests {
    @Test(arguments: [
        "|",
        "hello",
        "a <b>bold <i>both</i></b> <u>u</u> <s>s</s> <code>c</code>",
        "<a href=\"https://example.org/?a=1&b=2\">link</a> after",
        "a<br>b\n\nc",
        "- one\n- - nested\n- - - deeper\n- two",
        "3. three\n3. four\n- bullet",
        "> quote\n> - item\n> > nested quote",
        "``` code < html\n``` \n```   indented",
        "- item\n- ``` code in item",
        "```swift let x\n```swift \n```swift let y\n```c++ int y\n``` plain",
        "- item\n- ```a&b\"<c> odd name",
        "``` code\n``` ",
        "``` \n``` code",
        "``` \n``` ",
        "``` \n``` \n``` code\n``` \n``` \nafter",
        "two  spaces and trailing ",
        "\u{00A0}nbsp & ampersand",
    ])
    func roundTripsEditorHTML(markup: String) {
        let doc = document(markup)
        #expect(Document(html: doc.html) == doc, "\(doc.html)")
    }

    @Test func readsCommonTagsAndEntities() {
        let doc = Document(html: "<b>b</b><strong>s</strong> <i>i</i><em>e</em> <strike>x</strike> &lt;&#65;&#x42;&amp;&unknown; &nbsp;")
        #expect(doc.debugDescription == "<b>bs</b> <i>ie</i> <s>x</s> <AB&&unknown; \u{00A0}")
    }

    @Test func ignoresSourceFormattingWhitespace() {
        let html = """
        <p>
            first line
        </p>
        <ul>
            <li>item <b>bold</b></li>
        </ul>
        """
        #expect(Document(html: html).debugDescription == "first line\n- item <b>bold</b>")
    }

    @Test func plainTextAndMessageBreaks() {
        #expect(Document(html: "hello <b>world</b>").debugDescription == "hello <b>world</b>")
        #expect(Document(html: "one<br />two<ul><li>x</li></ul>three").debugDescription == "one<br>two\n- x\nthree")
    }

    @Test func implicitlyClosedParagraphsAndItems() {
        #expect(Document(html: "<p>a<p>b<ul><li>c<li>d</ul>").debugDescription == "a\nb\n- c\n- d")
    }

    @Test func multipleParagraphsInItemBecomeItems() {
        #expect(Document(html: "<ol><li><p>a</p><p>b</p></li></ol>").debugDescription == "1. a\n1. b")
    }

    @Test func messageHTMLKeepsEmptyLinesAtTheEdgesOfCode() {
        let doc = document("``` \n``` code\n``` ")
        #expect(doc.messageHTML == "<pre><code>\ncode\n\n</code></pre>")
        #expect(Document(html: doc.messageHTML) == doc)
    }

    @Test func finalNewlineOfCodeIsNotALine() {
        #expect(Document(html: "<pre><code>a\nb\n</code></pre>").debugDescription == "``` a\n``` b")
        #expect(Document(html: "<pre>\n<code>a</code></pre>").debugDescription == "``` a")
    }

    @Test func preWithoutCodeAndLeadingNewline() {
        #expect(Document(html: "<pre>\nline 1\n  line 2\n</pre>").debugDescription == "``` line 1\n```   line 2")
    }

    @Test(arguments: [
        ("<pre><code class=\"language-swift\">x</code></pre>", "```swift x"),
        ("<pre><code class='hljs language-c++ dark'>x</code></pre>", "```c++ x"),
        ("<pre class=\"language-swift\">x</pre>", "```swift x"),
        ("<pre class=\"language-js\"><code class=\"language-swift\">x</code></pre>", "```swift x"),
        ("<pre class=\"language-js\"><code>x</code></pre>", "```js x"),
        ("<pre><code class=\"language-\">x</code></pre>", "``` x"),
        ("<pre><code class=\"language-a`b\">x</code></pre>", "``` x"),
        ("<pre><code class=\"swift\">x</code></pre>", "``` x"),
        ("<pre><code class=\"language-swift\">x</code></pre><pre>y</pre>", "```swift x\n``` y"),
    ])
    func codeBlockLanguage(html: String, expected: String) {
        #expect(Document(html: html).debugDescription == expected)
    }

    @Test func dropsAttachmentCharacters() {
        let html = "<p>a\u{FFFC}b&#xFFFC;</p><pre>c\u{FFFC}</pre><a href=\"#\" data-mention-type=\"at-room\">\u{FFFC}</a>"
        #expect(Document(html: html).debugDescription == "ab\n``` c\n<@@room>")
    }

    @Test func skipsReplyFallbackScriptsAndComments() {
        let html = "<mx-reply><blockquote>quoted reply</blockquote></mx-reply><!-- note --><script>alert(1)</script>answer"
        #expect(Document(html: html).debugDescription == "answer")
    }

    @Test func emptyElementsKeepTheirParagraph() {
        #expect(Document(html: "<p>a</p><p></p><ul><li></li></ul>").debugDescription == "a\n\n-")
    }

    @Test(arguments: [
        ("<div><p>a</p></div>", "a"),
        ("<div><div><p>a</p><p>b</p></div></div>c", "a\nb\nc"),
        ("<div>\n  <h1>a</h1>\n</div>", "h1. a"),
        ("<p><ul><li><div><p>a</p></div></li></ul>", "- a"),
        ("<blockquote><div><p>a</p></div></blockquote>", "> a"),
        ("<div><pre>a</pre></div>", "``` a"),
        ("<div>a<p>b</p></div>", "a\nb"),
        // An element that is empty itself still is a line.
        ("<div><p></p></div>b", "\nb"),
        ("<div></div><p>b</p>", "\nb"),
        ("<div><br></div><p>b</p>", "<br>\nb"),
        // The level moves to the block that holds the heading's text.
        ("<h1><div>a</div></h1>b", "h1. a\nb"),
        ("<h2><p><b>a</b></p></h2><p>b</p>", "h2. <b>a</b>\nb"),
        ("<h1><h3>a</h3></h1>", "h3. a"),
        ("<h1><ul><li>a</li></ul></h1><p>b</p>", "- a\nb"),
    ])
    func blockInsideAnotherAddsNoEmptyParagraph(html: String, expected: String) {
        #expect(Document(html: html).debugDescription == expected)
    }

    @Test func malformedMarkupDegradesToText() {
        #expect(Document(html: "a < b <3 </").debugDescription == "a < b <3 </")
        #expect(Document(html: "<b>unclosed").debugDescription == "<b>unclosed</b>")
    }

    @Test func mentionsFromEditorHTML() {
        let doc = Document(html: "<a href=\"https://matrix.to/#/#room:x.org\" data-mention-type=\"room\">#room</a>")
        #expect(doc.paragraphs[0].inlines == [.mention(Mention(kind: .room, url: "https://matrix.to/#/#room:x.org", displayText: "#room"))])
    }

    @Test func setContentResetsHistory() {
        var m = ComposerModel()
        m.type("draft")
        m.setContent(html: "<p>new</p>")
        #expect(m.debugMarkup == "new|")
        #expect(m.actionState(for: .undo) == .disabled)
    }
}
