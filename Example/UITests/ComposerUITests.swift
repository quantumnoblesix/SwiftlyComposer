import XCTest

/// Typing flows through the real keyboard input path of the example app.
final class ComposerUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = await XCUIApplication()
        await app.launch()
    }

    @MainActor
    private var composer: XCUIElement { app.textViews["composer"] }

    @MainActor
    private func send() {
        app.buttons["Send"].tap()
    }

    /// Opens the formatting toolbar from the "+" menu.
    @MainActor
    private func showFormatting() {
        app.buttons["Add attachment"].tap()
        app.buttons["Text formatting"].tap()
    }

    @MainActor
    private func lastMessage(_ identifier: String) -> String {
        app.staticTexts.matching(identifier: identifier).allElementsBoundByIndex.last?.label ?? ""
    }

    @MainActor
    func testTypingWithBold() {
        composer.tap()
        composer.typeText("Hello ")
        showFormatting()
        app.buttons["Bold"].tap()
        composer.typeText("world")
        send()
        XCTAssertEqual(lastMessage("message.markdown"), "Hello **world**")
        XCTAssertEqual(lastMessage("message.html"), "Hello <strong>world</strong>")
    }

    @MainActor
    func testBulletedList() {
        composer.tap()
        showFormatting()
        app.buttons["Bulleted list"].tap()
        composer.typeText("one")
        send()
        XCTAssertEqual(lastMessage("message.html"), "<ul><li>one</li></ul>")
    }

    @MainActor
    func testMentionFromSuggestion() {
        composer.tap()
        composer.typeText("Hi @al")
        app.staticTexts["Alice"].tap()
        send()
        XCTAssertEqual(lastMessage("message.html"), "Hi <a href=\"https://matrix.to/#/@alice:example.org\">Alice</a> ")
    }

    @MainActor
    func testFormattingToolbarOpensAndCloses() {
        composer.tap()
        XCTAssertFalse(app.buttons["Bold"].exists)
        showFormatting()
        XCTAssertTrue(app.buttons["Bold"].waitForExistence(timeout: 2))
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.buttons["Bold"].waitForExistence(timeout: 1))
    }

    @MainActor
    func testDeletingTheLastCharacterBringsBackTheMicrophone() {
        composer.tap()
        XCTAssertTrue(app.buttons["Record voice message"].exists)
        composer.typeText("x")
        XCTAssertTrue(app.buttons["Send"].isEnabled)
        XCTAssertFalse(app.buttons["Record voice message"].exists)
        composer.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(app.buttons["Record voice message"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["Send"].exists)
    }

    @MainActor
    func testReturnContinuesAndLeavesList() {
        composer.tap()
        showFormatting()
        app.buttons["Bulleted list"].tap()
        composer.typeText("one\ntwo\n\nafter")
        send()
        XCTAssertEqual(lastMessage("message.html"), "<ul><li>one</li><li>two</li></ul>after")
    }

    @MainActor
    func testMarkdownShortcutsWhileTyping() {
        composer.tap()
        composer.typeText("- **bold** item")
        send()
        XCTAssertEqual(lastMessage("message.html"), "<ul><li><strong>bold</strong> item</li></ul>")
    }

    @MainActor
    func testHeadingAndSpoilerShortcuts() {
        composer.tap()
        composer.typeText("# Title\nThe end: ||secret||")
        send()
        let html = lastMessage("message.html")
        XCTAssertTrue(html.contains("<h1>Title</h1>"), html)
        XCTAssertTrue(html.contains("<span data-mx-spoiler>secret</span>"), html)
    }

    @MainActor
    func testCustomEmojiFromSuggestion() {
        composer.tap()
        composer.typeText("Hi :swi")
        app.staticTexts[":swift:"].tap()
        send()
        let html = lastMessage("message.html")
        XCTAssertTrue(html.contains("data-mx-emoticon") && html.contains("mxc://example.org/swift"), html)
    }

    @MainActor
    func testHoldingSendOffersSilentSending() {
        composer.tap()
        composer.typeText("quiet")
        app.buttons["Send"].press(forDuration: 1)
        let silent = app.buttons["Send silently"]
        XCTAssertTrue(silent.waitForExistence(timeout: 2))
        silent.tap()
        XCTAssertTrue(app.staticTexts["silent"].waitForExistence(timeout: 2))
        XCTAssertEqual(lastMessage("message.markdown"), "quiet")
    }

    @MainActor
    func testReplyFromContextMenu() {
        composer.tap()
        composer.typeText("first")
        send()
        app.staticTexts.matching(identifier: "message.markdown").firstMatch.press(forDuration: 1)
        app.buttons["Reply"].tap()
        XCTAssertTrue(app.staticTexts["Replying to Me"].waitForExistence(timeout: 2))
        composer.typeText("second")
        send()
        XCTAssertTrue(app.staticTexts["reply to Me"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["Replying to Me"].exists)
    }

    @MainActor
    private func choose(_ option: String) {
        app.buttons["Options"].tap()
        let button = app.buttons[option]
        XCTAssertTrue(button.waitForExistence(timeout: 2))
        button.tap()
    }

    @MainActor
    func testDraftKeepsItsReply() {
        composer.tap()
        composer.typeText("first")
        send()
        app.staticTexts.matching(identifier: "message.markdown").firstMatch.press(forDuration: 1)
        app.buttons["Reply"].tap()
        composer.typeText("later")
        choose("Save draft and clear")
        XCTAssertTrue(app.staticTexts["Replying to Me"].waitForNonExistence(timeout: 2))
        choose("Restore draft")
        XCTAssertTrue(app.staticTexts["Replying to Me"].waitForExistence(timeout: 2))
        send()
        XCTAssertTrue(app.staticTexts["reply to Me"].waitForExistence(timeout: 2))
        XCTAssertEqual(lastMessage("message.markdown"), "later")
    }

    @MainActor
    func testHandsFreeRecordingPausesResumesAndSends() {
        app.buttons["Record voice message"].tap()
        let pause = app.buttons["Pause recording"]
        XCTAssertTrue(pause.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Delete recording"].exists)
        pause.tap()
        let resume = app.buttons["Continue recording"]
        XCTAssertTrue(resume.waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Send")).count, 1, "only the recording's send button")
        XCTAssertFalse(composer.exists, "the hidden text view isn't exposed under the recording")
        XCTAssertTrue(app.buttons["Play"].exists)
        resume.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 3))
        send()
        let sent = app.staticTexts.matching(identifier: "message.markdown").allElementsBoundByIndex.last
        XCTAssertTrue(sent?.waitForExistence(timeout: 3) == true)
        XCTAssertTrue(lastMessage("message.markdown").hasPrefix("🎤 Voice message"))
        XCTAssertTrue(app.buttons["Record voice message"].waitForExistence(timeout: 3))

        // The field is back and still types.
        composer.tap()
        composer.typeText("after")
        send()
        XCTAssertEqual(lastMessage("message.markdown"), "after")
    }

    @MainActor
    func testCameraButtonHidesWhileTyping() {
        XCTAssertTrue(app.buttons["Camera"].exists)
        composer.tap()
        composer.typeText("x")
        XCTAssertFalse(app.buttons["Camera"].waitForExistence(timeout: 1))
        composer.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(app.buttons["Camera"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testStickerButtonInsideTheField() {
        composer.tap()
        app.buttons["Stickers"].tap()
        send()
        XCTAssertEqual(lastMessage("message.markdown"), "😄")
    }

    @MainActor
    func testHoldAndSlideUpLocksTheRecording() {
        let start = app.buttons["Record voice message"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.8, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -160)))
        XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 3))
        app.buttons["Delete recording"].tap()
        XCTAssertTrue(app.buttons["Record voice message"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testRecordingHidesTheFormattingToolbar() {
        composer.tap()
        showFormatting()
        XCTAssertTrue(app.buttons["Bold"].waitForExistence(timeout: 2))
        app.buttons["Record voice message"].tap()
        XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Bold"].exists)
        app.buttons["Delete recording"].tap()
    }
}
