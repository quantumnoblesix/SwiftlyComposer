#if canImport(UIKit)
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import SwiftlyComposer

/// A recorder that records nothing, for tests.
@MainActor
final class FakeRecorder: VoiceMessageRecorder {
    var denies = false
    var time: TimeInterval = 0
    var cancelled = false

    func start() async throws {
        if denies { throw VoiceRecordingError.permissionDenied }
    }

    func sampleLevel() -> Float { 0.5 }

    var currentTime: TimeInterval { time }

    func stop() async throws -> VoiceMessage {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fake-\(UUID().uuidString).m4a")
        FileManager.default.createFile(atPath: url.path, contents: Data())
        return VoiceMessage(fileURL: url, duration: time, waveform: [0.2, 0.8], contentType: "audio/mp4")
    }

    func cancel() { cancelled = true }
}

@MainActor
@Suite(.serialized) struct VoiceMessageTests {
    @Test func recordPreviewAndSend() async throws {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        composer.voiceRecorder = recorder
        var sent: [ComposerMessage] = []
        composer.onSend = { sent.append($0) }
        let reply = ComposerReply(id: "$1", senderName: "Alice", preview: "Hi")
        composer.startReply(reply)

        await composer.startVoiceRecording()
        #expect(composer.voiceState == .recording)
        recorder.time = 3
        await composer.stopVoiceRecording()
        guard case .preview(let message) = composer.voiceState else {
            Issue.record("expected a preview")
            return
        }
        #expect(message.duration == 3)

        composer.send()
        #expect(composer.voiceState == .idle)
        guard case .voice(let voice, let mode) = try #require(sent.first) else {
            Issue.record("expected a voice message")
            return
        }
        #expect(voice == message)
        #expect(mode == .reply(reply))
    }

    @Test func deletingCancelsRecording() async {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        composer.voiceRecorder = recorder
        await composer.startVoiceRecording()
        composer.deleteVoiceRecording()
        #expect(recorder.cancelled)
        #expect(composer.voiceState == .idle)
    }

    @Test func stopsAtMaximumDuration() async throws {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        composer.voiceRecorder = recorder
        composer.maximumVoiceMessageDuration = 1
        await composer.startVoiceRecording()
        recorder.time = 2
        for _ in 0..<40 where composer.voiceState == .recording {
            try await Task.sleep(for: .milliseconds(50))
        }
        guard case .preview = composer.voiceState else {
            Issue.record("expected the recording to stop at the limit, got \(composer.voiceState)")
            return
        }
        #expect(!composer.voiceLevels.isEmpty)
    }

    @Test func deniedMicrophoneReportsError() async {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        recorder.denies = true
        composer.voiceRecorder = recorder
        await composer.startVoiceRecording()
        #expect(composer.voiceState == .idle)
        #expect(composer.voiceError == .permissionDenied)
    }

    @Test func microphoneButtonOnlyWhenNothingToSend() {
        let composer = makeComposer()
        composer.voiceRecorder = FakeRecorder()
        #expect(composer.hasVoiceRecorder)
        #expect(!composer.canSend)
        composer.textView.insertText("x")
        #expect(composer.canSend)
    }

    @Test func waveformMaths() {
        #expect(Waveform.downsample([0, 1, 0, 1], to: 2) == [0.5, 0.5])
        #expect(Waveform.downsample([], to: 3) == [0, 0, 0])
        #expect(Waveform.downsample([1], to: 2) == [1, 1])
        #expect(Waveform.normalized(decibels: 0) == 1)
        #expect(Waveform.normalized(decibels: -160) == 0)
        #expect(VoiceWaveformView.resample([1, 1], to: 4) == [0, 0, 1, 1])
    }

    @Test func lockKeepsRecordingAndSendStopsAndSends() async throws {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        composer.voiceRecorder = recorder
        composer.voiceRecordingGesture = .hold
        var sent: [ComposerMessage] = []
        composer.onSend = { sent.append($0) }
        await composer.startVoiceRecording()
        composer.lockVoiceRecording()
        #expect(composer.isVoiceRecordingLocked)
        #expect(composer.voiceState == .recording)
        recorder.time = 4
        await composer.stopAndSendVoiceRecording()
        #expect(composer.voiceState == .idle)
        #expect(!composer.isVoiceRecordingLocked)
        guard case .voice(let voice, _) = try #require(sent.first) else {
            Issue.record("expected a voice message")
            return
        }
        #expect(voice.duration == 4)
    }

    @Test func cancellingResetsLock() async {
        let composer = makeComposer()
        composer.voiceRecorder = FakeRecorder()
        await composer.startVoiceRecording()
        composer.lockVoiceRecording()
        composer.deleteVoiceRecording()
        #expect(!composer.isVoiceRecordingLocked)
        #expect(composer.voiceState == .idle)
    }

    @Test func customRecordButtonRendersForBothGestures() {
        for gesture in [VoiceRecordingGesture.tap, .hold] {
            let composer = makeComposer()
            composer.voiceRecorder = FakeRecorder()
            composer.voiceRecordingGesture = gesture
            var states: [VoiceRecordButtonState] = []
            let bar = ComposerBar(viewModel: composer) { _ in }
                .recordButton { state in
                    let _ = states.append(state)
                    Image(systemName: "waveform.circle.fill")
                }
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 200))
            window.rootViewController = UIHostingController(rootView: bar)
            window.isHidden = false
            window.layoutIfNeeded()
            #expect(states.first == VoiceRecordButtonState(), "\(gesture)")
            window.isHidden = true
        }
    }
}
#endif
