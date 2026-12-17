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
}
