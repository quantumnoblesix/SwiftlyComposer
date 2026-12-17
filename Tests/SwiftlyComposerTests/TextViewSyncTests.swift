#if canImport(UIKit)
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import SwiftlyComposer

/// Keeps test windows alive while a test runs.
@MainActor private var windows: [UIWindow] = []

/// A composer whose text view sits in a window, like in an app.
@MainActor
func makeComposer(width: CGFloat = 320, style: UIUserInterfaceStyle = .light) -> ComposerViewModel {
    let viewModel = ComposerViewModel()
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 640))
    window.overrideUserInterfaceStyle = style
    window.backgroundColor = .systemBackground
    viewModel.textView.frame = CGRect(x: 0, y: 0, width: width, height: 400)
    window.addSubview(viewModel.textView)
    window.makeKeyAndVisible()
    windows.append(window)
    viewModel.focus()
    return viewModel
}

@MainActor
func expectInSync(_ viewModel: ComposerViewModel, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(viewModel.textView.textStorage.string == viewModel.model.document.renderedText, sourceLocation: sourceLocation)
    #expect(TextRange(viewModel.textView.selectedRange) == viewModel.model.selection, sourceLocation: sourceLocation)
}

@MainActor
@Suite(.serialized) struct TextViewSyncTests {
    @Test func textViewIsFirstResponder() {
        let composer = makeComposer()
        #expect(composer.textView.isFirstResponder)
        #expect(composer.isFocused)
    }

    @Test func typingUpdatesTheModel() {
        let composer = makeComposer()
        #expect(composer.isEmpty)
        composer.textView.insertText("hello")
        #expect(composer.model.plainText == "hello")
        #expect(!composer.isEmpty)
        expectInSync(composer)
    }

    @Test func formatToggledAtCursorStylesTypedText() throws {
        let composer = makeComposer()
        composer.textView.insertText("a")
        composer.apply(.bold)
        #expect(composer.actionStates[.bold] == .reversed)
        composer.textView.insertText("b")
        #expect(composer.model.markdown == "a**b**")
        let font = try #require(composer.textView.textStorage.attribute(.font, at: 1, effectiveRange: nil) as? UIFont)
        #expect(font.fontDescriptor.symbolicTraits.contains(.traitBold))
        expectInSync(composer)
    }

    @Test func boldShortcutFormatsSelection() {
        let composer = makeComposer()
        composer.textView.insertText("word")
        composer.textView.selectedRange = NSRange(location: 0, length: 4)
        composer.textView.toggleBoldface(nil)
        #expect(composer.model.markdown == "**word**")
        expectInSync(composer)
    }

    @Test func returnContinuesThenLeavesList() {
        let composer = makeComposer()
        composer.setContent(markdown: "- item")
        composer.textView.insertText("\n")
        #expect(composer.model.document.paragraphs.map(\.containers) == [[.list(.unordered)], [.list(.unordered)]])
        expectInSync(composer)
        composer.textView.insertText("\n")
        #expect(composer.model.document.paragraphs.map(\.containers) == [[.list(.unordered)], []])
        expectInSync(composer)
    }

    @Test func backspaceAtStartOfFirstItemLeavesList() {
        let composer = makeComposer()
        composer.setContent(markdown: "- a")
        composer.textView.selectedRange = NSRange(location: 0, length: 0)
        composer.textView.deleteBackward()
        #expect(composer.model.document.paragraphs[0].containers == [])
        expectInSync(composer)
    }

    @Test func backspaceJoinsParagraphs() {
        let composer = makeComposer()
        composer.setContent(markdown: "a\nb")
        composer.textView.selectedRange = NSRange(location: 2, length: 0)
        composer.textView.deleteBackward()
        #expect(composer.model.plainText == "ab")
        expectInSync(composer)
    }

    @Test func replacingAWordKeepsModelInStep() throws {
        let composer = makeComposer()
        composer.textView.insertText("teh cat")
        let textView = composer.textView
        let start = try #require(textView.position(from: textView.beginningOfDocument, offset: 0))
        let end = try #require(textView.position(from: textView.beginningOfDocument, offset: 3))
        textView.replace(try #require(textView.textRange(from: start, to: end)), withText: "the")
        #expect(composer.model.plainText == "the cat")
        expectInSync(composer)
    }

    @Test func mentionsAreAttachments() throws {
        let composer = makeComposer()
        composer.textView.insertText("hi @al")
        let suggestion = try #require(composer.suggestion)
        #expect(suggestion.key == .at)
        composer.insertMention(
            Mention(kind: .user, url: "https://matrix.to/#/@alice:x.org", displayText: "Alice"),
            replacing: suggestion
        )
        #expect(composer.textView.textStorage.attribute(.attachment, at: 3, effectiveRange: nil) is NSTextAttachment)
        #expect(composer.mentionsState.userIDs == ["@alice:x.org"])
        expectInSync(composer)
    }

    @Test func undoManagerUsesModelHistory() {
        let composer = makeComposer()
        composer.textView.insertText("hello")
        #expect(composer.textView.undoManager?.canUndo == true)
        composer.textView.undoManager?.undo()
        #expect(composer.model.plainText == "")
        expectInSync(composer)
    }

    @Test func plainTextModeEditsMarkdown() {
        let composer = makeComposer()
        composer.setContent(markdown: "**b**")
        composer.isPlainTextMode = true
        #expect(composer.textView.text == "**b**")
        composer.textView.insertText(" x")
        #expect(composer.content.html == "<strong>b</strong> x")
        composer.isPlainTextMode = false
        #expect(composer.model.markdown == "**b** x")
        expectInSync(composer)
    }

    @Test func pastesHTML() {
        let composer = makeComposer()
        let pasteboard = UIPasteboard.withUniqueName()
        pasteboard.setData(Data("<p>a <b>b</b></p><ul><li>c</li></ul>".utf8), forPasteboardType: UTType.html.identifier)
        composer.textView.insertText("x")
        composer.sync.paste(from: pasteboard)
        #expect(composer.model.markdown == "xa **b**\n\n- c")
        expectInSync(composer)
    }

    @Test func cutPutsHTMLOnPasteboard() {
        let composer = makeComposer()
        composer.setContent(markdown: "**bold** text")
        composer.textView.selectedRange = NSRange(location: 0, length: 4)
        let pasteboard = UIPasteboard.withUniqueName()
        #expect(composer.sync.copySelection(to: pasteboard, cut: true))
        let html = pasteboard.data(forPasteboardType: UTType.html.identifier).map { String(decoding: $0, as: UTF8.self) }
        #expect(html == "<p><strong>bold</strong></p>")
        #expect(composer.model.plainText == " text")
        expectInSync(composer)
    }

    @Test func slashCommandTurnsAutocorrectionOff() {
        let composer = makeComposer()
        composer.textView.insertText("/shrug")
        #expect(composer.textView.autocorrectionType == .no)
        composer.clear()
        #expect(composer.textView.autocorrectionType == .default)
        #expect(composer.isEmpty)
    }

    @Test func heightIsClamped() {
        let composer = makeComposer()
        #expect(composer.height(forWidth: 320) == composer.minHeight)
        composer.setContent(markdown: (1...30).map { "line \($0)" }.joined(separator: "\n"))
        #expect(composer.height(forWidth: 320) == composer.maxCompressedHeight)
        composer.isMaximised = true
        #expect(composer.height(forWidth: 320) == composer.maxExpandedHeight)
    }

    @Test func typingDoesNotRestyleUnchangedText() {
        let composer = makeComposer()
        composer.setContent(markdown: "**bold** and [Alice](https://matrix.to/#/@alice:x.org)")
        composer.textView.selectedRange = NSRange(location: composer.model.document.length, length: 0)
        let counter = EditCounter(storage: composer.textView.textStorage)
        composer.textView.insertText(" ")
        composer.textView.insertText("x")
        // Only UIKit's own two insertions: no restyling edits on top.
        #expect(counter.edits == 2)
        expectInSync(composer)
    }

    @Test func typingRightToLeftDoesNotRestyleUnchangedText() {
        let composer = makeComposer()
        composer.setContent(markdown: "- שלום **עולם**")
        composer.textView.selectedRange = NSRange(location: composer.model.document.length, length: 0)
        let counter = EditCounter(storage: composer.textView.textStorage)
        composer.textView.insertText("ם")
        composer.textView.insertText(" ")
        if #available(iOS 27, *) {
            withKnownIssue("iOS 27 resets a paragraph's writing direction to natural on typing; right-to-left paragraphs get it back with a restyle") {
                #expect(counter.edits == 2)
            }
        } else {
            #expect(counter.edits == 2)
        }
        expectInSync(composer)
    }

    @Test func differenceKeepsSurrogatePairsWhole() {
        let (range, text) = TextViewSync.difference(from: "a😀b", to: "a😁b")
        #expect(range == TextRange(start: 1, end: 3))
        #expect(text == "😁")
        let (insertRange, inserted) = TextViewSync.difference(from: "ab", to: "axb")
        #expect(insertRange == TextRange(start: 1, end: 1))
        #expect(inserted == "x")
    }

    @Test func ambiguousEditsMoveTowardsTheCursor() {
        // "a" typed at the start of "aa" looks like an insertion at the end.
        #expect(TextViewSync.difference(from: "aa", to: "aaa", near: 0) == (TextRange(start: 0, end: 0), "a"))
        #expect(TextViewSync.difference(from: "aa", to: "aaa", near: 1) == (TextRange(start: 1, end: 1), "a"))
        #expect(TextViewSync.difference(from: "aa", to: "aaa") == (TextRange(start: 2, end: 2), "a"))
        // Deleting one "l" of "hello" with the cursor after the first one.
        #expect(TextViewSync.difference(from: "hello", to: "helo", near: 3) == (TextRange(start: 3, end: 4), ""))
        #expect(TextViewSync.difference(from: "hello", to: "helo", near: 2) == (TextRange(start: 2, end: 3), ""))
        // A word-sized insertion.
        #expect(TextViewSync.difference(from: "abab", to: "ababab", near: 0) == (TextRange(start: 0, end: 0), "ab"))
    }

    @Test func boldTypedBeforeMatchingCharacterStaysWhereTyped() {
        let composer = makeComposer()
        composer.textView.insertText("a")
        composer.textView.selectedRange = NSRange(location: 0, length: 0)
        composer.apply(.bold)
        // Simulate an input path that skips the delegate and pending-edit hint.
        composer.textView.textStorage.replaceCharacters(in: NSRange(location: 0, length: 0), with: "a")
        composer.textView.selectedRange = NSRange(location: 1, length: 0)
        composer.sync.textViewDidChange(composer.textView)
        #expect(composer.model.markdown == "**a**a")
        expectInSync(composer)
    }
}
/// Counts character and attribute edits of a text storage.
@MainActor
final class EditCounter {
    var edits = 0
    private var observer: NSObjectProtocol?

    init(storage: NSTextStorage) {
        observer = NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.edits += 1 }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
}
#endif
