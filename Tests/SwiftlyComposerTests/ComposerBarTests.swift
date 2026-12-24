#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers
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
            .onAttachments { _ in }
            .attachmentButton(placement: .insideField(.trailing))
        let host = UIHostingController(rootView: bar)
        host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 200)
        host.view.layoutIfNeeded()
        #expect(composer.textView.window == nil || composer.textView.superview != nil)
        #expect(host.sizeThatFits(in: CGSize(width: 390, height: 1000)).height > 30)
    }

    // MARK: "+" button

    @Test func builtInPickersNeedAnAttachmentHandler() {
        let composer = ComposerViewModel()
        let bar = ComposerBar(viewModel: composer) { _ in }
        #expect(bar.visibleActions.map(\.id) == ["textFormatting"])
        let handled = bar.onAttachments { _ in }
        let pickers = CameraPicker.isAvailable ? ["photoLibrary", "camera", "files"] : ["photoLibrary", "files"]
        #expect(handled.visibleActions.map(\.id) == pickers + ["textFormatting"])
        #expect(handled.formattingToggle(false).visibleActions.map(\.id) == pickers)
        composer.isPlainTextMode = true
        #expect(handled.visibleActions.map(\.id) == pickers)
    }

    @Test func actionsCanBeReorderedRenamedAndExtended() {
        var ran = false
        let bar = ComposerBar(viewModel: ComposerViewModel()) { _ in }
            .attachmentActions([
                .custom(id: "poll", title: "Poll", image: Image(systemName: "chart.bar")) { ran = true },
                .textFormatting.title("Formatting"),
                .files,
            ])
        let actions = bar.visibleActions
        #expect(actions.map(\.id) == ["poll", "textFormatting"])
        let strings = ComposerStrings()
        #expect(actions[1].resolvedTitle(strings) == "Formatting")
        #expect(ComposerAttachmentAction.camera.resolvedTitle(strings) == strings.camera)
        if case .custom(let run) = actions[0].kind { run() }
        #expect(ran)
    }

    @Test func pickedFilesAreCopiedWithTheirKind() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let pdf = directory.appendingPathComponent("report.pdf")
        let png = directory.appendingPathComponent("photo.png")
        try Data("%PDF-1.4".utf8).write(to: pdf)
        try #require(UIImage(systemName: "star")?.pngData()).write(to: png)
        let attachments = AttachmentLoader.load([pdf, png])
        #expect(attachments.map(\.kind) == [.file, .image])
        #expect(attachments[0].fileURL.lastPathComponent == "report.pdf")
        #expect(attachments[0].fileURL != pdf)
        #expect(FileManager.default.fileExists(atPath: attachments[1].fileURL.path))
    }

    @Test func leadingButtonCanBeHiddenOrReplaced() {
        for bar in [
            ComposerBar(viewModel: ComposerViewModel()) { _ in }.leadingButton(.hidden),
            ComposerBar(viewModel: ComposerViewModel()) { _ in }.leadingButton { Text("Mine") },
        ] {
            let host = UIHostingController(rootView: bar)
            host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 200)
            host.view.layoutIfNeeded()
            #expect(host.sizeThatFits(in: CGSize(width: 390, height: 1000)).height > 30)
        }
    }

    // MARK: Accessories

    @Test func accessoriesFollowTheirVisibility() {
        let composer = makeComposer()
        let bar = ComposerBar(viewModel: composer) { _ in }
            .fieldAccessory(.trailing) { ComposerFieldButton(Image(systemName: "face.smiling"), label: "Stickers") {} }
            .fieldAccessory(.leading, visibility: .whileEmpty) { ComposerFieldButton(Image(systemName: "at"), label: "Mention") {} }
            .trailingAccessory { ComposerCircleButton(Image(systemName: "camera"), label: "Camera") {} }
        #expect(bar.isTrailingAccessoryShown)
        #expect(bar.isFieldAccessoryShown(.leading) && bar.isFieldAccessoryShown(.trailing))
        composer.textView.insertText("hi")
        #expect(!bar.isTrailingAccessoryShown)
        #expect(!bar.isFieldAccessoryShown(.leading))
        #expect(bar.isFieldAccessoryShown(.trailing))
        #expect(!ComposerBar(viewModel: composer) { _ in }.isFieldAccessoryShown(.trailing))

        let host = UIHostingController(rootView: bar)
        host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 200)
        host.view.layoutIfNeeded()
        #expect(host.sizeThatFits(in: CGSize(width: 390, height: 1000)).height > 30)
    }

    // MARK: Suggestions and top accessory

    private func typeSuggestion(_ text: String, in composer: ComposerViewModel) throws -> SuggestionPattern {
        composer.textView.insertText(text)
        return try #require(composer.suggestion)
    }

    @Test func completionsFillTheComposer() throws {
        let composer = makeComposer()
        composer.complete(try typeSuggestion("hi @al", in: composer), with: ComposerSuggestionItem.user(id: "@alice:example.org", displayName: "Alice").completion!)
        #expect(composer.mentionsState.userIDs.contains("@alice:example.org"))
        #expect(composer.suggestion == nil)

        composer.complete(try typeSuggestion("@ro", in: composer), with: ComposerSuggestionItem.atRoom().completion!)
        #expect(composer.mentionsState.hasAtRoomMention)

        composer.complete(try typeSuggestion(":smi", in: composer), with: ComposerSuggestionItem.emoji("😄", shortcode: "smile").completion!)
        #expect(composer.model.plainText.contains("😄"))
        #expect(!composer.model.plainText.contains(":smi"))

        var ran: SuggestionPattern?
        let pattern = try typeSuggestion(" #ra", in: composer)
        composer.complete(pattern, with: .custom { _, suggestion in ran = suggestion })
        #expect(ran == pattern)
    }

    @Test func commandCompletion() throws {
        let composer = makeComposer()
        composer.complete(try typeSuggestion("/sh", in: composer), with: ComposerSuggestionItem.command("shrug").completion!)
        #expect(composer.model.plainText.hasPrefix("/shrug"))
    }

    @Test func suggestionProviderAndTopAccessoryRender() async throws {
        let composer = makeComposer()
        var queries: [String] = []
        let bar = ComposerBar(viewModel: composer) { _ in }
            .suggestionProvider { suggestion in
                queries.append(suggestion.text)
                return [.user(id: "@alice:example.org", displayName: "Alice")]
            }
            .topAccessory { Text("Typing…") }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))
        window.rootViewController = UIHostingController(rootView: bar)
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        composer.textView.insertText("@al")
        for _ in 0..<40 where queries.isEmpty {
            try await Task.sleep(for: .milliseconds(25))
            window.layoutIfNeeded()
        }
        #expect(queries.last == "al")
    }

    // MARK: Bar style

    @Test func unifiedStyleSharesOneSurface() {
        var theme = ComposerTheme()
        #expect(theme.barStyle == .separated)
        #expect(theme.partSurface != nil)
        theme.barStyle = .unified
        #expect(theme.partSurface == nil)
        #expect(theme.isUnified)
    }

    @Test func unifiedBarRendersTypingAndRecording() async {
        let composer = makeComposer()
        composer.theme.barStyle = .unified
        let recorder = FakeRecorder()
        recorder.pauses = true
        composer.voiceRecorder = recorder
        composer.voiceRecordingGesture = .tap
        let bar = ComposerBar(viewModel: composer) { _ in }
            .trailingAccessory { ComposerCircleButton(Image(systemName: "camera"), label: "Camera") {} }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 300))
        window.rootViewController = UIHostingController(rootView: bar)
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        composer.textView.insertText("hello")
        window.layoutIfNeeded()
        composer.clear()
        await composer.startVoiceRecording()
        window.layoutIfNeeded()
        await composer.pauseVoiceRecording()
        window.layoutIfNeeded()
        #expect(composer.isVoiceRecordingHandsFree)
        composer.deleteVoiceRecording()
    }

    // MARK: Long text in the unified style

    @Test func buttonRowKeepsRoomBelowTheText() {
        let composer = makeComposer(width: 320)
        composer.textView.insertText("Non so cosa dire non ho voglia neanche io adesso ok")
        let before = composer.textView.sizeThatFits(CGSize(width: 320, height: 1000)).height
        composer.setBottomButtonRow(30)
        #expect(composer.textView.textContainerInset.bottom == 30)
        #expect(composer.textView.sizeThatFits(CGSize(width: 320, height: 1000)).height == before + 30)
        composer.setBottomButtonRow(0)
        #expect(composer.textView.textContainerInset.bottom == 0)
    }

    @Test func unifiedBarKeepsLongTextAboveItsButtons() async throws {
        let composer = ComposerViewModel()
        composer.theme.barStyle = .unified
        composer.voiceRecorder = FakeRecorder()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 400))
        window.rootViewController = UIHostingController(rootView: ComposerBar(viewModel: composer) { _ in })
        window.isHidden = false
        defer { window.isHidden = true }
        func settle() async {
            for _ in 0..<6 {
                window.layoutIfNeeded()
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        await settle()
        composer.focus()
        composer.textView.insertText("Hi")
        await settle()
        #expect(composer.textView.bottomButtonRow == 0)

        composer.textView.insertText(" there, this is a message long enough to wrap beside the buttons")
        await settle()
        #expect(composer.textView.bottomButtonRow > 0)
        // The field is as tall as its text with the room for the buttons.
        let needed = composer.textView.sizeThatFits(CGSize(width: composer.textView.bounds.width, height: 1000)).height
        #expect(abs(composer.textView.bounds.height - needed) < 1)

        composer.clear()
        await settle()
        #expect(composer.textView.bottomButtonRow == 0)
    }

    @Test func separatedBarNeverFlowsAroundButtons() async {
        let composer = ComposerViewModel()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 400))
        window.rootViewController = UIHostingController(rootView: ComposerBar(viewModel: composer) { _ in })
        window.isHidden = false
        defer { window.isHidden = true }
        composer.focus()
        composer.textView.insertText(String(repeating: "long text ", count: 12))
        for _ in 0..<6 {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(30))
        }
        #expect(composer.textView.bottomButtonRow == 0)
    }

    // MARK: Edits, drafts and captions

    @Test func sendingAnEditBringsBackTheDraftAndItsReply() {
        let composer = makeComposer()
        _ = collect(composer)
        let reply = ComposerReply(id: "$1", senderName: "Alice", preview: "Hello")
        composer.startReply(reply)
        composer.textView.insertText("my draft")
        composer.startEditing(ComposerEdit(id: "$2"), html: "old")
        composer.textView.insertText("er")
        composer.send()
        #expect(composer.model.plainText == "my draft")
        #expect(composer.mode == .reply(reply))
        composer.send()
        #expect(composer.isEmpty)
        #expect(composer.mode == .newMessage)
    }

    @Test func draftKeepsItsReply() throws {
        let composer = makeComposer()
        let reply = ComposerReply(id: "$1", senderName: "Alice", preview: "Hello", isThreaded: true)
        composer.startReply(reply)
        #expect(!composer.draft.isEmpty)
        composer.textView.insertText("answer")
        let data = try JSONEncoder().encode(composer.draft)

        let other = makeComposer()
        other.unfocus()
        other.restore(try JSONDecoder().decode(ComposerDraft.self, from: data))
        #expect(other.model.plainText == "answer")
        #expect(other.mode == .reply(reply))
        #expect(!other.isFocused)
    }

    @Test func draftOfAnEditKeepsTheOriginalAndWhatItInterrupted() throws {
        let composer = makeComposer()
        composer.textView.insertText("interrupted")
        composer.startEditing(ComposerEdit(id: "$2", kind: .editCaption), html: "old")
        let unchanged = composer.draft
        composer.textView.insertText("er")
        let data = try JSONEncoder().encode(composer.draft)

        let other = makeComposer()
        other.restore(unchanged)
        #expect(!other.canSend)
        other.restore(try JSONDecoder().decode(ComposerDraft.self, from: data))
        #expect(other.mode == .edit(ComposerEdit(id: "$2", kind: .editCaption)))
        #expect(other.canSend)
        other.cancelMode()
        #expect(other.model.plainText == "interrupted")
        #expect(other.mode == .newMessage)
    }

    @Test func draftsFromEarlierVersionsStillLoad() throws {
        let draft = try JSONDecoder().decode(ComposerDraft.self, from: Data(#"{"html":"<p>a</p>","markdown":"a"}"#.utf8))
        #expect(draft == ComposerDraft(html: "<p>a</p>", markdown: "a"))
        #expect(draft.mode == .newMessage)
    }

    @Test func loadedReplyFillsInOnlyItsOwnBanner() {
        let composer = makeComposer()
        composer.startReply(ComposerReply(id: "$1", senderName: "", preview: "", isLoading: true))
        composer.updateReply(ComposerReply(id: "$other", senderName: "Bob", preview: "No"))
        guard case .reply(let loading) = composer.mode else { Issue.record("not a reply"); return }
        #expect(loading.isLoading)
        let loaded = ComposerReply(id: "$1", senderName: "Alice", preview: "Hello")
        composer.updateReply(loaded)
        #expect(composer.mode == .reply(loaded))
    }

    // MARK: Handlers

    @Test func barUsesItsLatestSendHandler() {
        let composer = ComposerViewModel()
        var rooms: [String] = []
        func bar(room: String) -> ComposerBar { ComposerBar(viewModel: composer) { _ in rooms.append(room) } }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 300))
        let host = UIHostingController(rootView: bar(room: "first"))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        host.rootView = bar(room: "second")
        window.layoutIfNeeded()
        composer.textView.insertText("hi")
        composer.send()
        #expect(rooms == ["second"])
    }

    @Test func contentChangesAreReported() {
        let composer = makeComposer()
        var changes = 0
        composer.onContentChange = { changes += 1 }
        composer.textView.insertText("a")
        #expect(changes == 1)
        composer.textView.selectedRange = NSRange(location: 0, length: 1)
        #expect(changes == 1)
        composer.isPlainTextMode = true
        changes = 0
        composer.textView.insertText("b")
        #expect(changes == 1)
    }

    private func hasCommand(_ input: String, _ flags: UIKeyModifierFlags = [], in composer: ComposerViewModel) -> Bool {
        composer.textView.keyCommands?.contains { $0.input == input && $0.modifierFlags == flags } == true
    }

    @Test func upArrowEditsTheLastMessageOnlyWhenEmpty() {
        let composer = makeComposer()
        #expect(!hasCommand(UIKeyCommand.inputUpArrow, in: composer))
        composer.onEditLastMessage = { composer.startEditing(ComposerEdit(id: "$9"), html: "last") }
        #expect(hasCommand(UIKeyCommand.inputUpArrow, in: composer))
        composer.textView.insertText("x")
        #expect(!hasCommand(UIKeyCommand.inputUpArrow, in: composer))
        composer.clear()
        composer.sync.editLastMessage()
        #expect(composer.model.plainText == "last")
        #expect(!hasCommand(UIKeyCommand.inputUpArrow, in: composer))
    }

    @Test func commandReturnSendsUnlessTheAppUsesIt() {
        let composer = makeComposer()
        #expect(!hasCommand("\r", .command, in: composer))
        let sent = collect(composer)
        #expect(hasCommand("\r", .command, in: composer))
        composer.textView.insertText("hi")
        composer.sync.send()
        #expect(sent().count == 1)
        composer.textView.composerKeyCommands = [ComposerKeyCommand(input: "\r", modifierFlags: .command) {}]
        #expect(composer.textView.keyCommands?.filter { $0.input == "\r" && $0.modifierFlags == .command }.count == 1)
    }

    // MARK: Mentions switch

    @Test func mentionsCanBeTurnedOff() {
        let composer = makeComposer()
        composer.textView.insertText("@al")
        #expect(composer.suggestion?.key == .at)
        composer.allowsMentions = false
        #expect(composer.suggestion == nil)
        composer.insertAtRoomMention()
        #expect(composer.model.plainText == "@al")
        composer.setContent(html: #"<a href="https://matrix.to/#/@bob:x.org">Bob</a>"#)
        #expect(composer.mentionsState == MentionsState())
        composer.setContent(markdown: "")
        composer.textView.insertText(":smi")
        #expect(composer.suggestion?.key == .colon)
        composer.allowsMentions = true
        composer.setContent(html: #"<a href="https://matrix.to/#/@bob:x.org">Bob</a>"#)
        #expect(composer.mentionsState.userIDs == ["@bob:x.org"])
    }

    // MARK: Character limit

    @Test func typingPastTheLimitDoesNotShow() {
        let composer = makeComposer()
        composer.characterLimit = 3
        for character in "abcdef" { composer.textView.insertText(String(character)) }
        #expect(composer.model.plainText == "abc")
        expectInSync(composer)
        #expect(composer.canSend)
    }

    @Test func markdownModeKeepsToTheLimit() {
        let composer = makeComposer()
        composer.characterLimit = 5
        composer.isPlainTextMode = true
        composer.textView.insertText("abcd")
        composer.textView.selectedRange = NSRange(location: 1, length: 0)
        composer.textView.insertText("XYZ")
        #expect(composer.textView.text == "aXbcd")
        #expect(composer.plainText == "aXbcd")
        #expect(composer.textView.selectedRange == NSRange(location: 2, length: 0))
        composer.textView.deleteBackward()
        #expect(composer.plainText == "abcd")
    }

    @Test func tooLongAnEditCannotBeSent() {
        let composer = makeComposer()
        let sent = collect(composer)
        composer.voiceRecorder = FakeRecorder()
        composer.characterLimit = 5
        composer.setContent(markdown: "too long")
        #expect(composer.isOverCharacterLimit)
        #expect(!composer.canSend)
        composer.send()
        #expect(sent().isEmpty)
        #expect(composer.model.plainText == "too long")
        #expect(ComposerBar(viewModel: composer) { _ in }.trailingKind == .send)
    }

    @Test func microphoneNeverReplacesTypedText() {
        let composer = makeComposer()
        composer.voiceRecorder = FakeRecorder()
        composer.isSendingAllowed = false
        let bar = ComposerBar(viewModel: composer) { _ in }
        #expect(bar.trailingKind == .holdMicrophone)
        composer.textView.insertText("hi")
        #expect(bar.trailingKind == .send)
    }

    // MARK: Voice messages

    @Test func failedVoiceMessageCanBeSentAgain() async throws {
        struct Offline: Error {}
        let composer = makeComposer()
        composer.voiceRecorder = FakeRecorder()
        let reply = ComposerReply(id: "$1", senderName: "Alice", preview: "Hi")
        composer.startReply(reply)
        var modes: [ComposerMode] = []
        composer.onSendVoiceMessage = { _, mode in
            modes.append(mode)
            if modes.count == 1 { throw Offline() }
        }
        func settle() async throws {
            for _ in 0..<80 where composer.isSendingVoiceMessage { try await Task.sleep(for: .milliseconds(10)) }
        }
        await composer.startVoiceRecording()
        await composer.stopAndSendVoiceRecording()
        #expect(composer.isSendingVoiceMessage)
        composer.cancelMode()
        #expect(composer.mode == .reply(reply))
        try await settle()
        #expect(composer.voiceError == .sendingFailed)
        guard case .preview = composer.voiceState else { Issue.record("the recording is gone"); return }
        composer.send()
        try await settle()
        #expect(composer.voiceState == .idle)
        #expect(composer.mode == .newMessage)
        #expect(modes == [.reply(reply), .reply(reply)])
    }

    @Test func replyingWhileRecordingKeepsTheRecording() async {
        let composer = makeComposer()
        composer.voiceRecorder = FakeRecorder()
        await composer.startVoiceRecording()
        composer.startReply(ComposerReply(id: "$1", senderName: "Alice", preview: "Hi"))
        #expect(composer.voiceState == .recording)
        composer.startEditing(ComposerEdit(id: "$2"), html: "old")
        #expect(composer.voiceState == .idle)
    }

    @Test func everyVoiceErrorHasAMessage() {
        let composer = ComposerViewModel()
        let bar = ComposerBar(viewModel: composer) { _ in }
        for error in [VoiceRecordingError.permissionDenied, .failed("x"), .sendingFailed] {
            composer.voiceError = error
            #expect(!bar.errorMessage(ComposerStrings()).isEmpty)
        }
    }

    // MARK: Dropped files and the expand handle

    @Test func pastedFilesReachTheAttachmentHandler() async throws {
        let composer = ComposerViewModel()
        let bar = ComposerBar(viewModel: composer) { _ in }
        #expect(bar.attachmentReceiver == nil)
        var received: [ComposerAttachment] = []
        let png = try #require(UIImage(systemName: "star")?.pngData())
        let provider = NSItemProvider(item: png as NSData, typeIdentifier: UTType.png.identifier)
        let receive = try #require(bar.onAttachments { received = $0 }.attachmentReceiver)
        receive([provider])
        for _ in 0..<100 where received.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(received.map(\.kind) == [.image])

        var providers = 0
        let own = ComposerBar(viewModel: composer, pasteHandler: { providers = $0.count }) { _ in }.onAttachments { _ in }
        own.attachmentReceiver?([provider])
        #expect(providers == 1)
    }

    @Test func expandHandleFollowsItsVisibility() {
        let composer = makeComposer()
        let bar = ComposerBar(viewModel: composer) { _ in }
        #expect(!bar.showsExpandHandle)
        #expect(bar.expandHandle(.always).showsExpandHandle)
        #expect(!bar.expandHandle(.whileFormatting).showsExpandHandle)
        composer.isFormattingToolbarVisible = true
        #expect(bar.expandHandle(.whileFormatting).showsExpandHandle)
    }

    @Test func draggingTheHandleResizesTheField() {
        let composer = makeComposer()
        composer.maxExpandedHeight = 300
        let compressed = composer.height(forWidth: 320)
        composer.expansionDrag = -100
        #expect(composer.height(forWidth: 320) == compressed + 100)
        composer.expansionDrag = -1000
        #expect(composer.height(forWidth: 320) == 300)
        composer.expansionDrag = 50
        #expect(composer.height(forWidth: 320) == compressed)
        composer.isMaximised = true
        #expect(composer.height(forWidth: 320) == 250)
        composer.expansionDrag = 0
        #expect(composer.height(forWidth: 320) == 300)
    }

    // MARK: Mention rules

    @Test func mentionRulesKeepDefaultsWhenAppended() {
        let composer = makeComposer()
        #expect(composer.mentionRules.count == MentionRule.defaults.count)
        composer.mentionRules.append(.urlPrefix("https://chat.example.com/u/", kind: .user))
        composer.setContent(html: #"<a href="https://chat.example.com/u/carol">Carol</a> <a href="https://matrix.to/#/@bob:x.org">Bob</a>"#)
        #expect(composer.mentionsState.userIDs == ["carol", "@bob:x.org"])
        composer.mentionRules = [.urlPrefix("https://chat.example.com/u/", kind: .user)]
        composer.setContent(html: #"<a href="https://matrix.to/#/@bob:x.org">Bob</a>"#)
        #expect(composer.mentionsState.userIDs.isEmpty)
    }
}
#endif
