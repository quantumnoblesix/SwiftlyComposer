import Testing
@testable import ComposerCore

private let alice = Mention(kind: .user, url: "https://matrix.to/#/@alice:x.org", displayText: "Alice")

@Suite struct PermalinkTests {
    @Test func matrixToLinks() {
        #expect(MatrixPermalink("https://matrix.to/#/@alice:example.org")?.entity == .user("@alice:example.org"))
        #expect(MatrixPermalink("https://matrix.to/#/%23room%3Aexample.org?via=x.org")?.entity == .roomAlias("#room:example.org"))
        let event = MatrixPermalink("https://matrix.to/#/!abc:example.org/$evt?via=x.org")
        #expect(event?.entity == .roomID("!abc:example.org"))
        #expect(event?.eventID == "$evt")
    }

    @Test func matrixURIs() {
        #expect(MatrixPermalink("matrix:u/alice:example.org")?.entity == .user("@alice:example.org"))
        #expect(MatrixPermalink("matrix:r/room:example.org?action=join")?.entity == .roomAlias("#room:example.org"))
        let event = MatrixPermalink("matrix:roomid/abc:example.org/e/evt")
        #expect(event?.entity == .roomID("!abc:example.org"))
        #expect(event?.eventID == "$evt")
    }

    @Test func otherLinksAreNotPermalinks() {
        #expect(MatrixPermalink("https://example.org/#/@alice:x.org") == nil)
        #expect(MatrixPermalink("https://matrix.to/#/") == nil)
        #expect(MatrixPermalink("matrix:x/whatever") == nil)
    }

    @Test func detectorIgnoresEventLinks() {
        let detector = MatrixMentionDetector()
        #expect(detector.mentionKind(forURL: "https://matrix.to/#/@alice:x.org") == .user)
        #expect(detector.mentionKind(forURL: "https://matrix.to/#/#room:x.org") == .room)
        #expect(detector.mentionKind(forURL: "https://matrix.to/#/#room:x.org/$event") == nil)
        #expect(detector.mentionKind(forURL: "https://example.org") == nil)
    }
}

@Suite struct LinkTests {
    @Test func linkActions() {
        #expect(model("|").linkAction == .createWithText)
        #expect(model("a{ }|b").linkAction == .createWithText)
        #expect(model("{abc}|").linkAction == .create)
        #expect(model("<a href=\"https://x.org\">li|nk</a>").linkAction == .edit(url: "https://x.org"))
        #expect(model("<a href=\"https://x.org\">link|</a>").linkAction == .edit(url: "https://x.org"))
        #expect(model("``` |a").linkAction == .disabled)
        #expect(model("<code>a|b</code>").linkAction == .disabled)
        #expect(model("{a <@Alice> b}|").linkAction == .disabled)
    }

    @Test func linkActionState() {
        #expect(model("|").actionState(for: .link) == .enabled)
        #expect(model("<a href=\"https://x.org\">li|nk</a>").actionState(for: .link) == .reversed)
        #expect(model("``` |a").actionState(for: .link) == .disabled)
    }

    @Test func normalizesURLs() {
        #expect(ComposerModel.normalizedLinkURL(" example.org ") == "https://example.org")
        #expect(ComposerModel.normalizedLinkURL("me@example.org") == "mailto:me@example.org")
        #expect(ComposerModel.normalizedLinkURL("http://x.org") == "http://x.org")
        #expect(ComposerModel.normalizedLinkURL("matrix:u/a:x.org") == "matrix:u/a:x.org")
        #expect(ComposerModel.normalizedLinkURL("localhost:8080/a") == "https://localhost:8080/a")
    }

    @Test func linksSelection() {
        var m = model("{abc}|")
        m.setLink("example.org")
        #expect(m.debugMarkup == "<a href=\"https://example.org\">{abc}|</a>")
    }

    @Test func editsWholeLinkURL() {
        var m = model("<a href=\"https://x.org\">li|nk</a> after")
        m.setLink("https://y.org")
        #expect(m.debugMarkup == "<a href=\"https://y.org\">li|nk</a> after")
    }

    @Test func setLinkWithoutTextDoesNothing() {
        var m = model("a|")
        #expect(m.setLink("x.org").textUpdate == .keep)
    }

    @Test func insertsLinkWithText() {
        var m = model("go |")
        m.setLink("x.org", text: "site")
        #expect(m.debugMarkup == "go <a href=\"https://x.org\">site|</a>")
    }

    @Test func editsLinkTextAndURLTogether() {
        var m = model("see <a href=\"https://x.org\">ol|d</a>!")
        m.setLink("y.org", text: "new")
        #expect(m.debugMarkup == "see <a href=\"https://y.org\">new</a>|!")
    }

    @Test func removesWholeLink() {
        var m = model("<a href=\"https://x.org\">li|nk</a>")
        m.removeLinks()
        #expect(m.debugMarkup == "li|nk")
        m.apply(.undo)
        #expect(m.linkAction == .edit(url: "https://x.org"))
    }
}

@Suite struct MentionTests {
    @Test func replacesSuggestionWithMentionAndSpace() throws {
        var m = model("hi @al|")
        let suggestion = try #require(m.suggestionPattern)
        m.insertMention(alice, replacing: suggestion)
        #expect(m.debugMarkup == "hi <@Alice> |")
        #expect(m.suggestionPattern == nil)
    }

    @Test func reusesFollowingSpace() throws {
        var m = model("hi @al| there")
        m.insertMention(alice, replacing: try #require(m.suggestionPattern))
        #expect(m.debugMarkup == "hi <@Alice> |there")
    }

    @Test func insertsAtRoom() {
        var m = model("|")
        m.insertAtRoomMention()
        #expect(m.document.paragraphs[0].inlines.first == .mention(Mention(kind: .atRoom, url: nil, displayText: "@room")))
        #expect(m.mentionsState.hasAtRoomMention)
    }

    @Test func mentionInCodeBlockIsText() {
        var m = model("``` x |")
        m.insertMention(alice)
        #expect(m.debugMarkup == "``` x Alice|")
    }

    @Test func mentionsState() {
        var m = ComposerModel()
        m.insertMention(alice)
        m.insertMention(Mention(kind: .room, url: "https://matrix.to/#/#room:x.org", displayText: "Room"))
        m.insertMention(Mention(kind: .room, url: "matrix:roomid/abc:x.org", displayText: "Other"))
        m.insertMention(Mention(kind: .user, url: "https://example.org/not-matrix", displayText: "Bob"))
        #expect(m.mentionsState == MentionsState(
            userIDs: ["@alice:x.org"],
            roomIDs: ["!abc:x.org"],
            roomAliases: ["#room:x.org"],
            hasAtRoomMention: false
        ))
    }
}

@Suite struct SuggestionTests {
    @Test func detectsKeys() {
        #expect(model("@ali|").suggestionPattern == SuggestionPattern(key: .at, text: "ali", range: TextRange(start: 0, end: 4)))
        #expect(model("hey #ro|om").suggestionPattern == SuggestionPattern(key: .hash, text: "room", range: TextRange(start: 4, end: 9)))
        #expect(model(":smi|").suggestionPattern?.key == .colon)
        #expect(model("@|").suggestionPattern == SuggestionPattern(key: .at, text: "", range: TextRange(start: 0, end: 1)))
        #expect(model("<@Alice>@b|").suggestionPattern == SuggestionPattern(key: .at, text: "b", range: TextRange(start: 1, end: 3)))
    }

    @Test func slashOnlyAtStartOfMessage() {
        #expect(model("/sh|").suggestionPattern?.key == .slash)
        #expect(model("x /sh|").suggestionPattern == nil)
        #expect(model("x\n/sh|").suggestionPattern == nil)
    }

    @Test func noSuggestionWhereItDoesNotApply() {
        #expect(model("a@b|").suggestionPattern == nil)
        #expect(model("{@ab}|").suggestionPattern == nil)
        #expect(model("<code>@ab|</code>").suggestionPattern == nil)
        #expect(model("<a href=\"https://x.org\">@ab|</a>").suggestionPattern == nil)
        #expect(model("``` @ab|").suggestionPattern == nil)
        #expect(model("@ab |").suggestionPattern == nil)
    }

    @Test func customPrefixes() {
        var m = model("!pi|")
        #expect(m.suggestionPattern == nil)
        m.customSuggestionPatterns = ["!", "!!"]
        #expect(m.suggestionPattern == SuggestionPattern(key: .custom("!"), text: "pi", range: TextRange(start: 0, end: 3)))
        m.replaceText("!")
        m.select(.cursor(0))
        m.replaceText("!")
        #expect(m.suggestionPattern?.key == .custom("!!"))
    }

    @Test func updatesCarryTheSuggestion() {
        var m = ComposerModel()
        #expect(m.replaceText("@").suggestion?.key == .at)
        #expect(m.replaceText(" ").suggestion == nil)
    }

    @Test func replacesSuggestionText() throws {
        var m = model("hi :smi|")
        m.replaceText(of: try #require(m.suggestionPattern), with: "😄")
        #expect(m.debugMarkup == "hi 😄 |")
    }

    @Test func completesCommands() {
        var m = model("/sh|")
        #expect(m.isComposingCommand)
        m.setCommand("shrug")
        #expect(m.debugMarkup == "/shrug |")
        #expect(!model("//not a command").isComposingCommand)
    }
}

@Suite struct MentionImportTests {
    @Test func markdownLinksBecomeMentions() {
        let doc = Document(markdown: "hi [Alice](https://matrix.to/#/@alice:x.org)", mentionDetector: MatrixMentionDetector())
        #expect(doc.paragraphs[0].inlines == [.text("hi ", .plain), .mention(alice)])
        let plain = Document(markdown: "hi [Alice](https://matrix.to/#/@alice:x.org)")
        #expect(plain.paragraphs[0].inlines.last?.style?.link == "https://matrix.to/#/@alice:x.org")
    }

    @Test func messageHTMLLinksBecomeMentions() {
        let doc = Document(html: "<a href=\"https://matrix.to/#/#room:x.org\">Room</a> and <a href=\"https://matrix.to/#/#room:x.org/$e\">event</a>", mentionDetector: MatrixMentionDetector())
        #expect(doc.paragraphs[0].inlines.first == .mention(Mention(kind: .room, url: "https://matrix.to/#/#room:x.org", displayText: "Room")))
        #expect(doc.paragraphs[0].inlines.last?.style?.link == "https://matrix.to/#/#room:x.org/$e")
    }

    @Test func composerRoundTripsMentionsThroughMarkdown() {
        var m = ComposerModel()
        m.replaceText("hi ")
        m.insertMention(alice)
        m.replaceText("there")
        let original = m.document
        m.setContent(markdown: m.markdown)
        #expect(m.document == original)
    }
}

@Suite struct ReadmeExampleTests {
    @Test func mentionExample() throws {
        var composer = ComposerModel()
        composer.replaceText("Hello")
        composer.replaceText(" @ali")
        let suggestion = try #require(composer.suggestionPattern)
        #expect(suggestion.key == .at && suggestion.text == "ali")
        composer.insertMention(
            Mention(kind: .user, url: "https://matrix.to/#/@alice:example.org", displayText: "Alice"),
            replacing: suggestion
        )
        #expect(composer.mentionsState.userIDs == ["@alice:example.org"])
    }
}

@Suite struct MentionRulesTests {
    private func mentions(in document: Document) -> [Mention] {
        document.paragraphs.flatMap { paragraph in
            paragraph.inlines.compactMap { inline -> Mention? in
                if case .mention(let mention) = inline { return mention }
                return nil
            }
        }
    }

    @Test func defaultsRecogniseMatrixPermalinksOnly() {
        let rules = MentionRules()
        #expect(rules.mentionMatch(forURL: "https://matrix.to/#/@alice:x.org") == MentionMatch(kind: .user, id: "@alice:x.org"))
        #expect(rules.mentionMatch(forURL: "https://matrix.to/#/#room:x.org") == MentionMatch(kind: .room, id: "#room:x.org"))
        #expect(rules.mentionKind(forURL: "https://matrix.to/#/#room:x.org/$event") == nil)
        #expect(rules.mentionKind(forURL: "https://chat.example.com/u/alice") == nil)
    }

    @Test func prefixAndPatternRules() {
        let rules = MentionRules(MentionRule.defaults + [
            .urlPrefix("https://chat.example.com/u/", kind: .user),
            .urlPattern(#"^myapp://room/([a-z0-9]+)$"#, kind: .room),
            .urlPattern(#"^myapp://everyone$"#, kind: .user),
        ])
        #expect(rules.mentionMatch(forURL: "https://chat.example.com/u/alice%20b") == MentionMatch(kind: .user, id: "alice b"))
        #expect(rules.mentionMatch(forURL: "https://chat.example.com/u/") == nil)
        #expect(rules.mentionMatch(forURL: "myapp://room/general") == MentionMatch(kind: .room, id: "general"))
        #expect(rules.mentionMatch(forURL: "myapp://room/General!") == nil)
        #expect(rules.mentionMatch(forURL: "myapp://everyone") == MentionMatch(kind: .user, id: nil))
        // Defaults still apply.
        #expect(rules.mentionKind(forURL: "https://matrix.to/#/@bob:x.org") == .user)
    }

    @Test func invalidPatternMatchesNothing() {
        #expect(MentionRule.urlPattern("([", kind: .user).match(url: "([") == nil)
    }

    @Test func customRuleConvertsLinksAndReportsIDs() {
        let rules = MentionRules([
            MentionRule { url in url.hasPrefix("app://") ? MentionMatch(kind: .user, id: String(url.dropFirst(6))) : nil },
        ])
        let document = Document(
            html: #"Hi <a href="app://alice">Alice</a> and <a href="https://matrix.to/#/@bob:x.org">Bob</a>"#,
            mentionDetector: rules
        )
        #expect(mentions(in: document).map(\.displayText) == ["Alice"])
        #expect(document.mentionsState(using: rules).userIDs == ["alice"])
    }

    @Test func modelUsesItsRulesForMentionsState() {
        var model = ComposerModel()
        model.mentionDetector = MentionRules(MentionRule.defaults + [.urlPrefix("https://chat.example.com/u/", kind: .user)])
        _ = model.setContent(html: #"<a href="https://chat.example.com/u/carol">Carol</a> <a href="https://matrix.to/#/!r:x.org">Room</a>"#)
        #expect(model.mentionsState.userIDs == ["carol"])
        #expect(model.mentionsState.roomIDs == ["!r:x.org"])
    }
}
