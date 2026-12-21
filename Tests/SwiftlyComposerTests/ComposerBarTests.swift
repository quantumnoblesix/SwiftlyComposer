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

    @Test func shortLastLineRunsBetweenCornerButtons() throws {
        let composer = makeComposer(width: 320)
        composer.textView.insertText("Non so cosa dire non ho voglia neanche io adesso ok")
        composer.setCornerButtons(.init(leading: 40, trailing: 80))
        let paths = composer.textView.textContainer.exclusionPaths.map(\.bounds)
        #expect(paths.count == 2)
        #expect(composer.textView.textContainerInset.bottom == 0)
        // The room sits on the last line, at both corners.
        let lastLine = try #require(paths.first)
        #expect(lastLine.minX == 0 && lastLine.width == 40)
        #expect(lastLine.minY > 0)
        #expect(paths[1].maxX == 320)
        composer.setCornerButtons(nil)
        #expect(composer.textView.textContainer.exclusionPaths.isEmpty)
    }

    @Test func longLastLineGivesTheButtonsTheirOwnLine() {
        let composer = makeComposer(width: 320)
        composer.textView.insertText("Non so cosa dire non ho voglia neanche io")
        let before = composer.textView.sizeThatFits(CGSize(width: 320, height: 1000)).height
        composer.setCornerButtons(.init(leading: 40, trailing: 80))
        #expect(composer.textView.textContainer.exclusionPaths.isEmpty)
        #expect(composer.textView.textContainerInset.bottom > 0)
        #expect(composer.textView.sizeThatFits(CGSize(width: 320, height: 1000)).height > before)
    }

    @Test func unifiedBarFlowsLongTextAroundItsButtons() async throws {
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
        #expect(composer.textView.cornerButtons == nil)

        composer.textView.insertText(" there, this is a message long enough to wrap beside the buttons")
        await settle()
        let corners = try #require(composer.textView.cornerButtons)
        #expect(corners.leading > 0 && corners.trailing > 0)
        // The field is as tall as its text with the room for the buttons.
        let needed = composer.textView.sizeThatFits(CGSize(width: composer.textView.bounds.width, height: 1000)).height
        #expect(abs(composer.textView.bounds.height - needed) < 1)

        composer.clear()
        await settle()
        #expect(composer.textView.cornerButtons == nil)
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
        #expect(composer.textView.cornerButtons == nil)
    }
}
#endif
