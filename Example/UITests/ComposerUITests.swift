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

    @MainActor
    private func lastMessage(_ identifier: String) -> String {
        app.staticTexts.matching(identifier: identifier).allElementsBoundByIndex.last?.label ?? ""
    }

    @MainActor
    func testTypingWithBold() {
        composer.tap()
        composer.typeText("Hello ")
        app.buttons["Bold"].tap()
        composer.typeText("world")
        send()
        XCTAssertEqual(lastMessage("message.markdown"), "Hello **world**")
        XCTAssertEqual(lastMessage("message.html"), "Hello <strong>world</strong>")
    }

    @MainActor
    func testBulletedList() {
        composer.tap()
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
    func testUndo() {
        composer.tap()
        composer.typeText("draft")
        app.buttons["Undo"].tap()
        XCTAssertFalse(app.buttons["Send"].isEnabled)
    }

    @MainActor
    func testDeletingTheLastCharacterShowsPlaceholder() {
        composer.tap()
        composer.typeText("x")
        XCTAssertTrue(app.buttons["Send"].isEnabled)
        composer.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertFalse(app.buttons["Send"].isEnabled)
    }

    @MainActor
    func testReturnContinuesAndLeavesList() {
        composer.tap()
        app.buttons["Bulleted list"].tap()
        composer.typeText("one\ntwo\n\nafter")
        send()
        XCTAssertEqual(lastMessage("message.html"), "<ul><li>one</li><li>two</li></ul>after")
    }
}
