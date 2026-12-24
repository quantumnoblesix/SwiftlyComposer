import Testing
@testable import ComposerCore

@Suite struct MarkdownExportTests {
    @Test func emptyDocumentIsEmptyString() {
        #expect(Document().markdown == "")
    }

    @Test func inlineFormats() {
        let doc = document("a <b>bold <i>both</i></b> <u>u</u> <s>s</s> <code>c</code>")
        #expect(doc.markdown == "a **bold *both*** <u>u</u> ~~s~~ `c`")
    }

    @Test func movesWhitespaceOutsideDelimiters() {
        #expect(document("<b>bold </b>plain<i> it</i>").markdown == "**bold** plain *it*")
    }

    @Test func paragraphsUseSingleNewlines() {
        #expect(document("one\ntwo").markdown == "one\ntwo")
    }

    @Test func lineBreaks() {
        let doc = document("a<br>b")
        #expect(doc.markdown == "a\\\nb")
        #expect(doc.messageMarkdown == "a\nb")
    }

    @Test func escapesSyntax() {
        var m = ComposerModel()
        m.replaceText("# not *a* heading_ [x] snake_case")
        #expect(m.markdown == "\\# not \\*a\\* heading\\_ \\[x\\] snake_case")
        m.setContent(Document(plainText: "1. not a list"))
        #expect(m.markdown == "1\\. not a list")
    }

    @Test(arguments: ["&amp;", "a &lt;b&gt; &#65; &#x41; &copy;", "&&amp;", "\\&amp;", "&unknown;", "&amp"])
    func characterReferencesInTextAreKept(text: String) {
        let doc = Document(plainText: text)
        #expect(Document(markdown: doc.markdown) == doc, "\(doc.markdown)")
        #expect(Document(markdown: doc.messageMarkdown) == doc, "\(doc.messageMarkdown)")
        let link = Document(paragraphs: [Paragraph(inlines: [.text(text, TextStyle(formats: [.bold], link: "https://x.org/?a=1&copy;=2&b=(&lt;)"))])])
        #expect(Document(markdown: link.markdown) == link, "\(link.markdown)")
        let code = Document(paragraphs: [Paragraph(inlines: [.text(text, TextStyle(formats: [.inlineCode]))])])
        #expect(Document(markdown: code.markdown) == code, "\(code.markdown)")
    }

    @Test func plainAmpersandsStayReadable() {
        #expect(Document(plainText: "R&D & a&b; c").markdown == "R&D & a\\&b; c")
        #expect(document("<a href=\"https://x.org/?a=1&b=2\">l</a>").markdown == "[l](https://x.org/?a=1&b=2)")
    }

    @Test func codeSpanWithBackticks() {
        #expect(document("<code>a`b</code>").markdown == "``a`b``")
    }

    @Test func links() {
        #expect(document("<a href=\"https://x.org\">site</a>").markdown == "[site](https://x.org)")
        #expect(document("<a href=\"https://x.org/a (b)\">s</a>").markdown == "[s](<https://x.org/a (b)>)")
    }

    @Test func listsQuotesAndCode() {
        let doc = document("- a\n- - b\n- c\n3. three\n3. four\n> q\n> - item\n``` code\n```   more\nafter")
        #expect(doc.markdown == """
        - a
          - b
        - c

        3. three
        4. four

        > q
        >
        > - item

        ```
        code
          more
        ```

        after
        """.replacing("> \n", with: ">\n"))
    }

    @Test func codeBlockLanguage() {
        let doc = document("```swift let x\n```swift let y")
        #expect(doc.markdown == "```swift\nlet x\nlet y\n```")
        #expect(doc.messageMarkdown == doc.markdown)
    }

    @Test(arguments: ["", "a b", "a`b", "a\nb", "a\u{FFFC}"])
    func unusableCodeBlockLanguageIsLeftOut(language: String) {
        let doc = Document(paragraphs: [Paragraph(containers: [.codeBlock(language: language)], inlines: [.text("x", .plain)])])
        #expect(doc.markdown == "```\nx\n```")
        #expect(doc.messageMarkdown == "```\nx\n```")
    }

    @Test func mentions() {
        let doc = Document(paragraphs: [Paragraph(inlines: [
            .text("hi ", .plain),
            .mention(Mention(kind: .user, url: "https://matrix.to/#/@alice:x.org", displayText: "Alice")),
            .text(" ", .plain),
            .mention(Mention(kind: .atRoom, url: nil, displayText: "@room")),
        ])])
        #expect(doc.markdown == "hi [Alice](https://matrix.to/#/@alice:x.org) @room")
        #expect(doc.messageMarkdown == "hi Alice @room")
    }
}

@Suite struct MarkdownImportTests {
    @Test func inlineFormats() {
        let doc = Document(markdown: "a **bold *both*** <u>u</u> ~~s~~ `c` _it_")
        #expect(doc.debugDescription == "a <b>bold <i>both</i></b> <u>u</u> <s>s</s> <code>c</code> <i>it</i>")
    }

    @Test func softBreaksStartParagraphsAndHardBreaksAreLineBreaks() {
        #expect(Document(markdown: "one\ntwo\\\nthree\n\nfour").debugDescription == "one\ntwo<br>three\nfour")
    }

    @Test func blocks() {
        let markdown = """
        # Title

        > quote
        > - item

        5. five
        6. six
           - nested

        ```swift
        let x = 1

        ```
        ---
        end
        """
        #expect(Document(markdown: markdown).debugDescription == """
        h1. Title
        > quote
        > - item
        5. five
        5. six
        5. - nested
        ```swift let x = 1
        ```swift
        end
        """)
    }

    @Test func codeBlockLanguageIsTheFirstWordOfTheInfoString() {
        #expect(Document(markdown: "``` swift title=\"a b\"\nx\n```").debugDescription == "```swift x")
        #expect(Document(markdown: "~~~ a`b\nx\n~~~").debugDescription == "``` x")
        #expect(Document(markdown: "    indented").debugDescription == "``` indented")
    }

    @Test func dropsAttachmentCharacters() {
        #expect(Document(markdown: "a\u{FFFC}b `c\u{FFFC}`\n\n```\nd\u{FFFC}\n```").debugDescription == "ab <code>c</code>\n``` d")
    }

    @Test func autolinksAndLinks() {
        let doc = Document(markdown: "see [docs](https://x.org), <https://y.org> and https://z.org")
        // Bare URLs stay text; receiving clients linkify them.
        #expect(doc.debugDescription == "see <a href=\"https://x.org\">docs</a>, <a href=\"https://y.org\">https://y.org</a> and https://z.org")
    }

    @Test func htmlBlocks() {
        #expect(Document(markdown: "<p>from <b>html</b></p>").debugDescription == "from <b>html</b>")
    }

    @Test func tablesBecomeRows() {
        let doc = Document(markdown: "| a | b |\n|---|---|\n| 1 | **2** |")
        #expect(doc.debugDescription == "a | b\n1 | <b>2</b>")
    }

    @Test(arguments: [
        "hello",
        "a <b>bold <i>both</i></b> <u>u</u> <s>s</s> <code>c</code>",
        "# not *a* heading_ [x] snake_case \\ back",
        "1. not a list",
        "a<br>b",
        "<a href=\"https://x.org\">link</a> after",
        "- one\n- - nested\n- - - deeper\n- two",
        "3. three\n3. four\n- bullet",
        "> quote\n> - item\n> > nested",
        "``` code\n```   indented\n``` a ``` fence",
        "```swift let x\n```swift \n```c++ int y\n``` plain",
        "- item\n- ```objective-c code in item",
        "```a&amp;b\\*\"<c> odd name",
        "- item\n- 1. ordered child",
        "first\nsecond",
    ])
    func roundTripsEditorMarkdown(markup: String) {
        let doc = document(markup)
        #expect(Document(markdown: doc.markdown) == doc, "\(doc.markdown)")
    }

    @Test func emptyParagraphsAreLost() {
        let doc = document("a\n\nb")
        #expect(Document(markdown: doc.markdown) == document("a\nb"))
    }

    @Test func readmeExample() {
        var m = ComposerModel()
        m.setContent(markdown: "**Hi** there\n- one\n- two")
        #expect(m.html == "<p><strong>Hi</strong> there</p><ul><li>one</li><li>two</li></ul>")
    }

    @Test func composerContent() {
        var m = ComposerModel()
        m.setContent(markdown: "**hi**\nthere")
        #expect(m.content == ComposerContent(markdown: "**hi**\nthere", html: "<strong>hi</strong><br />there"))
    }
}
