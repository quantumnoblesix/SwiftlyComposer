#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import SwiftlyComposer

/// The attachment tray, link previews, send options and transcription as the bar connects them.
@MainActor
@Suite(.serialized) struct BarFeatureTests {
    private struct Sent {
        var message: ComposerMessage
        var details: ComposerSendDetails
    }

    private final class Outbox { var sent: [Sent] = [] }

    /// Shows a bar in a window, which connects its handlers.
    private func show(_ bar: ComposerBar) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))
        window.rootViewController = UIHostingController(rootView: bar)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        return window
    }

    private func wait(until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    private func pdf() throws -> ComposerAttachment {
        let url = try AttachmentLoader.newTemporaryURL(named: "plan.pdf")
        try Data("%PDF-1.4".utf8).write(to: url)
        return ComposerAttachment(kind: .file, fileURL: url, contentType: .pdf)
    }

    private func composerWithQueue(_ outbox: Outbox) -> (ComposerViewModel, ComposerAttachmentQueue) {
        let composer = makeComposer()
        let queue = ComposerAttachmentQueue(maximumItemCount: 3)
        composer.attachmentQueue = queue
        composer.onSendWithDetails = { outbox.sent.append(Sent(message: $0, details: $1)) }
        return (composer, queue)
    }

    // MARK: Attachments

    @Test func attachmentsAreSentWithTheirCaption() async throws {
        let outbox = Outbox()
        let (composer, queue) = composerWithQueue(outbox)
        let reply = ComposerReply(id: "$1", senderName: "Alice", preview: "Hi")
        composer.startReply(reply)
        queue.add(try pdf())
        #expect(!composer.canSend, "still loading")
        composer.textView.insertText("the plan")
        #expect(!composer.canSend, "still loading, also with text")
        composer.send()
        #expect(outbox.sent.isEmpty)
        try await wait { !queue.isLoading }
        #expect(composer.canSend)
        composer.send()
        guard case .attachments(let files, let caption, _, let mode) = try #require(outbox.sent.first).message else {
            Issue.record("expected attachments")
            return
        }
        #expect(files.map(\.fileURL.lastPathComponent) == ["plan.pdf"])
        #expect(FileManager.default.fileExists(atPath: files[0].fileURL.path))
        #expect(caption.markdown == "the plan")
        #expect(mode == .reply(reply))
        #expect(queue.isEmpty)
        #expect(composer.isEmpty)
        #expect(composer.mode == .newMessage)
        #expect(!composer.canSend)
    }

    @Test func attachmentsNeedNoCaption() async throws {
        let outbox = Outbox()
        let (composer, queue) = composerWithQueue(outbox)
        queue.add(try pdf())
        try await wait { !queue.isLoading }
        composer.textView.insertText("  ")
        composer.send()
        guard case .attachments(_, let caption, _, _) = try #require(outbox.sent.first).message else { return }
        #expect(caption == ComposerContent(markdown: "", html: ""))
    }

    @Test func failedAttachmentsStayWhenTheTextIsSent() async throws {
        let outbox = Outbox()
        let (composer, queue) = composerWithQueue(outbox)
        queue.add(files: [URL(fileURLWithPath: "/nowhere/missing.pdf")])
        try await wait { queue.hasFailures }
        #expect(!composer.canSend)
        composer.textView.insertText("hi")
        composer.send()
        guard case .text = try #require(outbox.sent.first).message else { Issue.record("expected text"); return }
        #expect(queue.items.count == 1)
        composer.clear()
        #expect(queue.isEmpty)
    }

    @Test func attachmentsWaitWhileEditing() async throws {
        let outbox = Outbox()
        let (composer, queue) = composerWithQueue(outbox)
        let bar = ComposerBar(viewModel: composer) { _ in }
        #expect(bar.visibleActions.map(\.id).contains("photoLibrary"))
        queue.add(try pdf())
        try await wait { !queue.isLoading }
        #expect(bar.showsTray)
        composer.startEditing(ComposerEdit(id: "$2"), html: "old")
        #expect(!bar.showsTray)
        #expect(bar.attachmentReceiver == nil)
        #expect(!bar.visibleActions.map(\.id).contains("photoLibrary"))
        composer.textView.insertText("er")
        composer.send()
        guard case .text(_, _, let mode) = try #require(outbox.sent.first).message else { Issue.record("expected text"); return }
        #expect(mode == .edit(ComposerEdit(id: "$2")))
        #expect(bar.showsTray)
        #expect(queue.items.count == 1)
    }

    @Test func microphoneGivesWayToAttachments() async throws {
        let (composer, queue) = composerWithQueue(Outbox())
        composer.voiceRecorder = FakeRecorder()
        let bar = ComposerBar(viewModel: composer) { _ in }
        #expect(bar.trailingKind == .holdMicrophone)
        queue.add(try pdf())
        #expect(bar.trailingKind == .send)
        queue.removeAll()
        #expect(bar.trailingKind == .holdMicrophone)
    }

    @Test func pastedFilesGoToTheQueue() async throws {
        let (composer, queue) = composerWithQueue(Outbox())
        var received = 0
        let bar = ComposerBar(viewModel: composer) { _ in }.onAttachments { received += $0.count }
        let png = try #require(UIImage(systemName: "star")?.pngData())
        bar.attachmentReceiver?([NSItemProvider(item: png as NSData, typeIdentifier: UTType.png.identifier)])
        #expect(queue.items.map(\.kind) == [.image])
        try await wait { !queue.isLoading }
        #expect(received == 0)
    }

    // MARK: Send options

    @Test func scheduledMessageNeverGoesOutAtOnce() {
        let composer = makeComposer()
        var sent: [ComposerMessage] = []
        composer.onSend = { sent.append($0) }
        composer.textView.insertText("later")
        #expect(!composer.canDeliver)
        composer.send(ComposerDelivery(date: .now.addingTimeInterval(3600)))
        #expect(sent.isEmpty)
        #expect(composer.model.plainText == "later")
    }

    @Test func deliveryReachesTheHandler() throws {
        let composer = makeComposer()
        let outbox = Outbox()
        let window = show(ComposerBar(viewModel: composer) { outbox.sent.append(Sent(message: $0, details: $1)) }.sendOptions([.silent, .schedule]))
        defer { window.isHidden = true }
        #expect(composer.canDeliver)
        composer.textView.insertText("psst")
        composer.send(ComposerDelivery(isSilent: true))
        #expect(outbox.sent.map(\.details.delivery) == [ComposerDelivery(isSilent: true)])
    }

    @Test func voiceMessagesCarryTheirDelivery() async throws {
        let composer = makeComposer()
        composer.voiceRecorder = FakeRecorder()
        composer.onSendWithDetails = { _, _ in }
        composer.onSendVoiceMessage = { _, _ in }
        await composer.startVoiceRecording()
        #expect(!composer.canDeliver, "the voice handler wouldn't be told")
        await composer.stopAndSendVoiceRecording(ComposerDelivery(isSilent: true))
        #expect(composer.voiceState == .recording)

        var deliveries: [ComposerDelivery] = []
        composer.onSendVoiceMessageWithDelivery = { _, _, delivery in deliveries.append(delivery) }
        #expect(composer.canDeliver)
        await composer.stopAndSendVoiceRecording(ComposerDelivery(isSilent: true))
        try await wait { composer.voiceState == .idle }
        #expect(deliveries == [ComposerDelivery(isSilent: true)])
    }

    // MARK: Link previews

    private struct TitleProvider: ComposerLinkPreviewProvider {
        func preview(for url: URL) async throws -> ComposerLinkPreview? { ComposerLinkPreview(url: url, title: "Title") }
    }

    @Test func linkPreviewIsSentWithTheMessage() async throws {
        let composer = makeComposer()
        let outbox = Outbox()
        composer.onSendWithDetails = { outbox.sent.append(Sent(message: $0, details: $1)) }
        composer.textView.insertText("see https://example.org/a")
        #expect(composer.linkPreviews.state == .hidden)
        composer.linkPreviewProvider = TitleProvider()
        try await wait { composer.linkPreviews.preview != nil }
        composer.send()
        #expect(outbox.sent.first?.details.linkPreview?.url.absoluteString == "https://example.org/a")
        #expect(composer.linkPreviews.state == .hidden)
    }

    @Test func onlyVisibleWebLinksArePreviewed() {
        let document = Document(html: """
        <p><a href="https://matrix.to/#/@alice:x.org">Alice</a> <a href="https://a.org">a</a> \
        <span data-mx-spoiler>https://secret.org</span> <code>https://code.org</code> https://b.org/<b>path</b></p>\
        <pre><code>https://block.org</code></pre>
        """, mentionDetector: MentionRules(MentionRule.defaults))
        #expect(document.previewableLinks.map(\.absoluteString) == ["https://a.org", "https://b.org/path"])
    }

    // MARK: Suggestions and links

    @Test func returnChoosesTheHighlightedSuggestion() async throws {
        let composer = makeComposer()
        composer.returnKeyBehavior = .send
        let outbox = Outbox()
        let bar = ComposerBar(viewModel: composer) { outbox.sent.append(Sent(message: $0, details: $1)) }
            .suggestionProvider { _ in [.user(id: "@alice:x.org", displayName: "Alice"), .user(id: "@ali:x.org", displayName: "Ali")] }
        let window = show(bar)
        defer { window.isHidden = true }
        composer.textView.insertText("@al")
        try await wait { composer.sync.suggestionNavigator.items.count == 2 }
        composer.sync.moveSuggestionHighlight(by: 1)
        composer.textView.insertText("\n")
        #expect(outbox.sent.isEmpty)
        #expect(composer.model.plainText == "Ali ")
    }

    @Test func barDoesNotKeepTheViewModelAlive() async throws {
        weak var released: ComposerViewModel?
        autoreleasepool {
            let composer = ComposerViewModel()
            released = composer
            let window = show(ComposerBar(viewModel: composer) { _ in })
            #expect(composer.sync.onEditLink != nil)
            window.isHidden = true
            window.rootViewController = nil
        }
        // UIKit lets go of a closed window in its own time.
        try await wait { released == nil }
    }

    // MARK: Transcription

    private struct FakeTranscriber: VoiceTranscribing {
        var result: Result<String, VoiceTranscriptionError>
        func transcribe(_ fileURL: URL, locale: Locale) async throws -> String { try result.get() }
    }

    @Test func transcriptGoesWithTheVoiceMessage() async throws {
        let composer = makeComposer()
        composer.voiceRecorder = FakeRecorder()
        composer.voiceTranscriber = FakeTranscriber(result: .success("hello there"))
        var transcripts: [String?] = []
        composer.onSend = { if case .voice(let voice, _) = $0 { transcripts.append(voice.transcript) } }
        await composer.startVoiceRecording()
        composer.transcribeVoiceRecording()
        #expect(composer.voiceTranscription == .none, "nothing to transcribe while recording")
        await composer.stopVoiceRecording()
        composer.transcribeVoiceRecording()
        #expect(composer.voiceTranscription == .transcribing)
        try await wait { composer.voiceTranscription == .finished("hello there") }
        composer.send()
        #expect(transcripts == ["hello there"])
        #expect(composer.voiceTranscription == .none)
    }

    @Test func continuingARecordingDropsItsTranscript() async throws {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        recorder.pauses = true
        composer.voiceRecorder = recorder
        composer.voiceTranscriber = FakeTranscriber(result: .failure(.noSpeech))
        await composer.startVoiceRecording()
        await composer.pauseVoiceRecording()
        composer.transcribeVoiceRecording()
        try await wait { composer.voiceTranscription == .failed(.noSpeech) }
        await composer.resumeVoiceRecording()
        #expect(composer.voiceTranscription == .none)
        composer.deleteVoiceRecording()
    }

    // MARK: Strings and icons

    @Test func everyToolbarActionHasAnIconAndALabel() {
        let strings = ComposerStrings()
        for action in ComposerAction.allCases {
            #expect(ComposerTheme.Icons.defaultActionIcons[action] != nil, "\(action)")
            #expect(!strings.label(for: action).isEmpty)
        }
        #expect(strings.label(for: .heading2) == "Heading 2")
    }
}
#endif
