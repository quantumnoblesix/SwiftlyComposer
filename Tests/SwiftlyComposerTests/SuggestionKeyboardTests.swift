#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
@testable import SwiftlyComposer

/// Presses a hardware key the way UIKit does: through the matching key command, preferring
/// the last one as the app's own come last. Returns `false` if none is offered.
@MainActor
@discardableResult
func press(_ input: String, _ modifiers: UIKeyModifierFlags = [], in composer: ComposerViewModel) -> Bool {
    let textView = composer.textView
    let command = textView.keyCommands?.last { $0.input == input && $0.modifierFlags == modifiers }
    guard let command, let action = command.action else { return false }
    textView.perform(action, with: command)
    return true
}

@MainActor
@Suite(.serialized) struct SuggestionKeyboardTests {
    private let people = [
        ComposerSuggestionItem.user(id: "@alice:x.org", displayName: "Alice"),
        ComposerSuggestionItem.user(id: "@alina:x.org", displayName: "Alina"),
        ComposerSuggestionItem.user(id: "@alma:x.org", displayName: "Alma"),
    ]

    /// A composer with `text` typed and the list open, connected like the bar does.
    private func makeSuggesting(_ text: String = "hi @al", returnKey: ReturnKeyBehavior = .newline) -> ComposerViewModel {
        let composer = makeComposer()
        composer.returnKeyBehavior = returnKey
        let navigator = composer.sync.suggestionNavigator
        navigator.choose = { [unowned composer] item in
            guard let suggestion = composer.suggestion, let completion = item.completion else { return }
            composer.complete(suggestion, with: completion)
        }
        composer.textView.insertText(text)
        #expect(composer.suggestion != nil)
        navigator.setItems(people, for: composer.suggestion)
        return composer
    }

    // MARK: Navigator

    @Test func highlightWrapsAndResets() {
        let navigator = SuggestionNavigator()
        #expect(navigator.highlightedIndex == nil)
        navigator.moveHighlight(by: 1)
        #expect(!navigator.chooseHighlighted())
        navigator.setItems(people)
        #expect(navigator.highlightedItem?.title == "Alice")
        navigator.moveHighlight(by: -1)
        #expect(navigator.highlightedItem?.title == "Alma")
        navigator.moveHighlight(by: 1)
        #expect(navigator.highlightedIndex == 0)
        navigator.moveHighlight(by: 2)
        navigator.setItems([people[1]])
        #expect(navigator.highlightedItem?.title == "Alina")
        navigator.setItems([])
        #expect(navigator.highlightedIndex == nil)
        #expect(navigator.highlightedItem == nil)
    }

    // MARK: Hardware keys

    @Test(arguments: [ReturnKeyBehavior.newline, .send])
    func arrowsMoveAndReturnChooses(returnKey: ReturnKeyBehavior) throws {
        let composer = makeSuggesting(returnKey: returnKey)
        var sent = 0
        composer.onSend = { _ in sent += 1 }
        #expect(press(UIKeyCommand.inputDownArrow, in: composer))
        #expect(press(UIKeyCommand.inputDownArrow, in: composer))
        #expect(press(UIKeyCommand.inputUpArrow, in: composer))
        #expect(composer.sync.suggestionNavigator.highlightedItem?.title == "Alina")
        #expect(press("\r", in: composer))
        #expect(composer.mentionsState.userIDs == ["@alina:x.org"])
        #expect(sent == 0)
        expectInSync(composer)
        // The bar clears the rows a moment later; until then the keys are already free.
        #expect(!press(UIKeyCommand.inputDownArrow, in: composer))
        #expect(!press("\t", in: composer))
    }

    @Test func tabChooses() throws {
        let composer = makeSuggesting()
        #expect(press("\t", in: composer))
        #expect(composer.mentionsState.userIDs == ["@alice:x.org"])
    }

    @Test func escapeClosesTheListBeforeLeavingAReply() throws {
        let composer = makeSuggesting()
        composer.startReply(ComposerReply(id: "1", senderName: "Bob", preview: "hello"))
        let navigator = composer.sync.suggestionNavigator
        #expect(press(UIKeyCommand.inputEscape, in: composer))
        #expect(navigator.items.isEmpty)
        #expect(composer.mode != .newMessage)
        // The same word doesn't open it again, whatever the provider finds.
        composer.textView.insertText("i")
        navigator.setItems(people, for: composer.suggestion)
        #expect(navigator.items.isEmpty)
        #expect(press(UIKeyCommand.inputEscape, in: composer))
        #expect(composer.mode == .newMessage)
        // Another word does.
        composer.textView.insertText(" @a")
        navigator.setItems(people, for: composer.suggestion)
        #expect(navigator.items.count == 3)
    }

    @Test func dismissalEndsWithTheSuggestion() throws {
        let composer = makeSuggesting()
        press(UIKeyCommand.inputEscape, in: composer)
        let navigator = composer.sync.suggestionNavigator
        navigator.setItems([], for: nil)
        navigator.setItems(people, for: composer.suggestion)
        #expect(navigator.items.count == 3)
    }

    @Test func rowsOfAnotherWordAreIgnored() throws {
        let composer = makeSuggesting()
        composer.textView.insertText(" #ro")
        #expect(composer.suggestion?.key == .hash)
        #expect(!composer.sync.isChoosingSuggestion)
        #expect(!press("\r", in: composer))
    }

    @Test func keysAreUnchangedWithoutRows() {
        let composer = makeComposer()
        composer.returnKeyBehavior = .send
        var edits = 0
        var sent: [ComposerMessage] = []
        composer.onEditLastMessage = { edits += 1 }
        composer.onSend = { sent.append($0) }
        #expect(press(UIKeyCommand.inputUpArrow, in: composer))
        #expect(edits == 1)
        composer.textView.insertText("@al")
        #expect(!press(UIKeyCommand.inputUpArrow, in: composer))
        #expect(!press(UIKeyCommand.inputDownArrow, in: composer))
        #expect(!press("\t", in: composer))
        #expect(!press("\r", in: composer))
        composer.textView.insertText("\n")
        #expect(sent.count == 1)
    }

    @Test func shiftAndCommandReturnKeepWorkingWithRows() throws {
        let composer = makeSuggesting(returnKey: .send)
        var sent = 0
        composer.onSend = { _ in sent += 1 }
        #expect(press("\r", .shift, in: composer))
        #expect(composer.model.plainText == "hi @al\n")
        #expect(press("\r", .command, in: composer))
        #expect(sent == 1)
    }

    @Test func appKeyCommandsWin() throws {
        let composer = makeSuggesting()
        var pressed = 0
        composer.textView.composerKeyCommands = [.enter { pressed += 1 }]
        #expect(composer.textView.keyCommands?.count { $0.input == "\r" && $0.modifierFlags == [] } == 1)
        press("\r", in: composer)
        #expect(pressed == 1)
        #expect(composer.model.plainText == "hi @al")
    }

    @Test func composedTextKeepsItsKeys() throws {
        let composer = makeSuggesting(returnKey: .send)
        var sent = 0
        composer.onSend = { _ in sent += 1 }
        composer.textView.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        for key in [UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow, UIKeyCommand.inputEscape, "\t", "\r"] {
            #expect(!press(key, in: composer), "\(key)")
        }
        #expect(composer.textView.markedTextRange != nil)
        #expect(composer.sync.suggestionNavigator.highlightedIndex == 0)
        #expect(composer.mentionsState.userIDs.isEmpty)
        #expect(sent == 0)
    }

    // MARK: Return on the software keyboard

    @Test func softwareReturnChoosesWhenItSends() throws {
        let composer = makeSuggesting(returnKey: .send)
        var sent = 0
        composer.onSend = { _ in sent += 1 }
        composer.textView.insertText("\n")
        #expect(composer.mentionsState.userIDs == ["@alice:x.org"])
        #expect(sent == 0)
        composer.textView.insertText("\n")
        #expect(sent == 1)
    }

    @Test func softwareReturnChoosesThroughTheDelegate() throws {
        let composer = makeSuggesting(returnKey: .send)
        let end = NSRange(location: 6, length: 0)
        #expect(!composer.sync.textView(composer.textView, shouldChangeTextIn: end, replacementText: "\n"))
        #expect(composer.mentionsState.userIDs == ["@alice:x.org"])
    }

    @Test func softwareReturnStartsAParagraphOtherwise() throws {
        let composer = makeSuggesting(returnKey: .newline)
        composer.textView.insertText("\n")
        #expect(composer.model.plainText == "hi @al\n")
        #expect(composer.mentionsState.userIDs.isEmpty)
    }

    // MARK: List

    /// The height the list takes at a text size.
    private func listHeight(rows: Int, size: DynamicTypeSize) -> CGFloat {
        let items = (0..<rows).map { ComposerSuggestionItem(id: "\($0)", title: "Row \($0)", subtitle: "Subtitle") }
        let list = ComposerSuggestionList(items: items, theme: .default, highlightedID: "0") { _ in }
        let controller = UIHostingController(rootView: list.environment(\.dynamicTypeSize, size))
        controller.safeAreaRegions = []
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        RunLoop.main.run(until: .now + 0.1)
        return controller.sizeThatFits(in: CGSize(width: 390, height: 844)).height
    }

    @Test func rowsGrowWithDynamicType() {
        #expect(listHeight(rows: 1, size: .large) == 52)
        #expect(listHeight(rows: 10, size: .large) == 52 * 4.5)
        #expect(listHeight(rows: 1, size: .xSmall) >= 44)
        let large = listHeight(rows: 1, size: .accessibility5)
        #expect(large > 80)
        #expect(abs(listHeight(rows: 10, size: .accessibility5) - large * 2.5) < 1)
        #expect(listHeight(rows: 10, size: .accessibility5) < 500)
    }
}
#endif
