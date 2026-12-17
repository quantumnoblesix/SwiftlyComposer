#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
@testable import SwiftlyComposer

@MainActor
@Suite(.serialized) struct ComposerBarTests {
    private func collect(_ composer: ComposerViewModel) -> () -> [ComposerMessage] {
        final class Box { var messages: [ComposerMessage] = [] }
        let box = Box()
        composer.onSend = { box.messages.append($0) }
        return { box.messages }
    }

    @Test func sendPassesContentAndClears() throws {
        let composer = makeComposer()
        let sent = collect(composer)
        for character in "**hi**" { composer.textView.insertText(String(character)) }
        #expect(composer.canSend)
        composer.send()
        let message = try #require(sent().first)
        guard case .text(let content, _, let mode) = message else { Issue.record("not text"); return }
        #expect(content.html == "<strong>hi</strong>")
        #expect(mode == .newMessage)
        #expect(composer.isEmpty)
    }

    @Test func whitespaceOnlyCannotBeSent() {
        let composer = makeComposer()
        composer.textView.insertText("   ")
        #expect(!composer.canSend)
        composer.isSendingAllowed = false
        composer.textView.insertText("x")
        #expect(!composer.canSend)
    }

    @Test func replyIsSentWithItsContext() throws {
        let composer = makeComposer()
        let sent = collect(composer)
        let reply = ComposerReply(id: "$1", senderName: "Alice", preview: "Hello")
        composer.startReply(reply)
        composer.textView.insertText("Hi")
        composer.send()
        guard case .text(_, _, let mode) = try #require(sent().first) else { return }
        #expect(mode == .reply(reply))
        #expect(composer.mode == .newMessage)
    }

    @Test func editingRestoresDraftWhenCancelled() {
        let composer = makeComposer()
        composer.textView.insertText("my draft")
        composer.startEditing(ComposerEdit(id: "$2"), html: "<p>old <b>text</b></p>")
        #expect(composer.model.markdown == "old **text**")
        #expect(!composer.canSend)
        composer.cancelMode()
        #expect(composer.model.plainText == "my draft")
        #expect(composer.mode == .newMessage)
    }

    @Test func unchangedEditJustLeavesEditMode() {
        let composer = makeComposer()
        let sent = collect(composer)
        composer.startEditing(ComposerEdit(id: "$2"), html: "<p>same</p>")
        composer.send()
        #expect(sent().isEmpty)
        #expect(composer.mode == .newMessage)
    }

    @Test func changedEditIsSent() throws {
        let composer = makeComposer()
        let sent = collect(composer)
        composer.startEditing(ComposerEdit(id: "$2"), html: "<p>old</p>")
        composer.textView.insertText("er")
        #expect(composer.canSend)
        composer.send()
        guard case .text(let content, _, let mode) = try #require(sent().first) else { return }
        #expect(content.markdown == "older")
        #expect(mode == .edit(ComposerEdit(id: "$2")))
    }

    @Test func returnSendsWhenConfigured() {
        let composer = makeComposer()
        let sent = collect(composer)
        composer.returnKeyBehavior = .send
        #expect(composer.textView.returnKeyType == .send)
        composer.textView.insertText("hi")
        composer.textView.insertText("\n")
        #expect(sent().count == 1)
        #expect(composer.isEmpty)
    }

    @Test func returnStartsParagraphByDefault() {
        let composer = makeComposer()
        let sent = collect(composer)
        composer.textView.insertText("a\nb")
        #expect(sent().isEmpty)
        #expect(composer.model.document.paragraphs.count == 2)
    }

    @Test func escapeCancelsReply() {
        let composer = makeComposer()
        composer.startReply(ComposerReply(id: "$1", senderName: "Bob", preview: "x"))
        #expect(composer.sync.handleEscape())
        #expect(composer.mode == .newMessage)
        #expect(!composer.sync.handleEscape())
    }

    @Test func draftRoundTrips() {
        let composer = makeComposer()
        composer.setContent(markdown: "- **one**\n- two")
        let draft = composer.draft
        composer.clear()
        composer.restore(draft)
        #expect(composer.model.markdown == "- **one**\n- two")
        #expect(ComposerViewModel().draft.isEmpty)
    }

    @Test func barRendersInAHostingController() {
        let composer = ComposerViewModel()
        let bar = ComposerBar(viewModel: composer, placeholder: "Message") { _ in }
            .attachmentMenu { Button("Photo") {} }
            .attachmentButton(placement: .insideField(.trailing))
        let host = UIHostingController(rootView: bar)
        host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 200)
        host.view.layoutIfNeeded()
        #expect(composer.textView.window == nil || composer.textView.superview != nil)
        #expect(host.sizeThatFits(in: CGSize(width: 390, height: 1000)).height > 30)
    }
}
#endif
