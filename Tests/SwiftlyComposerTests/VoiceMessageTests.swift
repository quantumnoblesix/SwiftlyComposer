#if canImport(UIKit)
import AVFoundation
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
    var pauses = false
    var stopped = false
    private(set) var resumed = 0

    var supportsPausing: Bool { pauses }

    private(set) var paused = 0
    /// Runs while pausing, before the message is returned.
    var whilePausing: (() async -> Void)?

    func pause() async throws -> VoiceMessage {
        paused += 1
        await whilePausing?()
        return try await message()
    }

    func resume() async throws {
        resumed += 1
    }

    var onStart: (() -> Void)?

    func start() async throws {
        onStart?()
        if denies { throw VoiceRecordingError.permissionDenied }
    }

    func sampleLevel() -> Float { 0.5 }

    var currentTime: TimeInterval { time }

    func stop() async throws -> VoiceMessage {
        stopped = true
        return try await message()
    }

    private func message() async throws -> VoiceMessage {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fake-\(UUID().uuidString).m4a")
        FileManager.default.createFile(atPath: url.path, contents: Data())
        return VoiceMessage(fileURL: url, duration: time, waveform: [0.2, 0.8], contentType: "audio/mp4")
    }

    func cancel() { cancelled = true }
}

/// An audio recorder the system has stopped: its time reads whatever the test says.
private final class StubAudioRecorder: AVAudioRecorder, @unchecked Sendable {
    nonisolated(unsafe) var time: TimeInterval = 0
    override var currentTime: TimeInterval { time }
    override func stop() {}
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

    // MARK: Hands-free recording

    @Test func pauseListenResumeAndSend() async throws {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        recorder.pauses = true
        composer.voiceRecorder = recorder
        composer.voiceRecordingGesture = .tap
        var sent: [ComposerMessage] = []
        composer.onSend = { sent.append($0) }
        await composer.startVoiceRecording()
        #expect(composer.isVoiceRecordingHandsFree)
        #expect(composer.canPauseVoiceRecording)

        recorder.time = 2
        await composer.pauseVoiceRecording()
        guard case .paused(let paused) = composer.voiceState else {
            Issue.record("expected a pause, got \(composer.voiceState)")
            return
        }
        #expect(paused.duration == 2)
        #expect(composer.isVoiceRecordingHandsFree)

        await composer.resumeVoiceRecording()
        #expect(composer.voiceState == .recording)
        #expect(recorder.resumed == 1)

        recorder.time = 5
        await composer.pauseVoiceRecording()
        await composer.stopAndSendVoiceRecording()
        #expect(recorder.stopped)
        #expect(composer.voiceState == .idle)
        guard case .voice(let voice, _) = try #require(sent.first) else {
            Issue.record("expected a voice message")
            return
        }
        #expect(voice.duration == 5)
    }

    @Test func recorderThatCantPauseStopsInstead() async {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        composer.voiceRecorder = recorder
        await composer.startVoiceRecording()
        #expect(!composer.canPauseVoiceRecording)
        await composer.pauseVoiceRecording()
        guard case .preview = composer.voiceState else {
            Issue.record("expected a finished message, got \(composer.voiceState)")
            return
        }
        await composer.resumeVoiceRecording()
        #expect(recorder.resumed == 0)
    }

    @Test func deletingWhilePausedCancels() async {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        recorder.pauses = true
        composer.voiceRecorder = recorder
        await composer.startVoiceRecording()
        await composer.pauseVoiceRecording()
        composer.deleteVoiceRecording()
        #expect(recorder.cancelled)
        #expect(composer.voiceState == .idle)
    }

    @Test func sendFinishesARecordingInProgress() async throws {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        composer.voiceRecorder = recorder
        var sent: [ComposerMessage] = []
        composer.onSend = { sent.append($0) }
        await composer.startVoiceRecording()
        composer.send()
        for _ in 0..<40 where sent.isEmpty {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(sent.count == 1)
        #expect(composer.voiceState == .idle)
    }

    @Test func holdingIsNotHandsFreeUntilLocked() async {
        let composer = makeComposer()
        composer.voiceRecorder = FakeRecorder()
        composer.voiceRecordingGesture = .hold
        #expect(!composer.isVoiceRecordingHandsFree)
        await composer.startVoiceRecording()
        #expect(!composer.isVoiceRecordingHandsFree)
        composer.lockVoiceRecording()
        #expect(composer.isVoiceRecordingHandsFree)
    }

    @Test func liveWaveformScrolls() {
        #expect(VoiceWaveformView.scroll([1, 2, 3], to: 2) == [2, 3])
        #expect(VoiceWaveformView.scroll([1], to: 3) == [0, 0, 1])
    }

    @Test func handsFreeViewRendersInEveryState() async {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        recorder.pauses = true
        composer.voiceRecorder = recorder
        let bar = ComposerBar(viewModel: composer) { _ in }
            .voiceRecordingAccessory { Image(systemName: "1.circle") }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 300))
        window.rootViewController = UIHostingController(rootView: bar)
        window.isHidden = false
        defer { window.isHidden = true }
        await composer.startVoiceRecording()
        window.layoutIfNeeded()
        await composer.pauseVoiceRecording()
        window.layoutIfNeeded()
        await composer.stopVoiceRecording()
        window.layoutIfNeeded()
        #expect(composer.isVoiceRecordingHandsFree)
        composer.deleteVoiceRecording()
    }

    @Test func audioSegmentsAreJoined() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let first = directory.appendingPathComponent("a.m4a")
        let second = directory.appendingPathComponent("b.m4a")
        try writeTone(to: first, seconds: 0.6)
        try writeTone(to: second, seconds: 0.9)
        let output = directory.appendingPathComponent("joined.m4a")
        try await AudioRecorder.join([first, second], into: output)
        let duration = try await AVURLAsset(url: output).load(.duration).seconds
        #expect(abs(duration - 1.5) < 0.15, "\(duration)")
    }

    @Test func customRendererDrawsInsteadOfTheShape() {
        final class Recorder: VoiceWaveformRenderer, @unchecked Sendable {
            var contexts: [VoiceWaveformRenderContext] = []
            func draw(_ waveform: VoiceWaveformRenderContext, in context: inout GraphicsContext) {
                contexts.append(waveform)
                context.fill(Path(CGRect(origin: .zero, size: waveform.size)), with: .color(waveform.color))
            }
        }
        let recorder = Recorder()
        let style = VoiceWaveformStyle(renderer: recorder, color: .red)
        let renderer = ImageRenderer(content: VoiceWaveformView(levels: [0.1, 0.5, 0.9], progress: 0.5, style: style, isLive: false).frame(width: 100, height: 20))
        _ = renderer.uiImage
        let waveform = try? #require(recorder.contexts.first)
        #expect(waveform?.color == .red)
        #expect(waveform?.levels(count: 3) == [0.1, 0.5, 0.9])
        #expect(waveform?.isPlayed(x: 40) == true)
        #expect(waveform?.isPlayed(x: 60) == false)
    }

    @Test func recordingHidesTheFormattingToolbar() async {
        let composer = makeComposer()
        composer.voiceRecorder = FakeRecorder()
        composer.isFormattingToolbarVisible = true
        await composer.startVoiceRecording()
        #expect(!composer.isFormattingToolbarVisible)
        composer.deleteVoiceRecording()
    }

    @Test func holdIsTheDefaultGesture() {
        #expect(ComposerViewModel().voiceRecordingGesture == .hold)
    }

    // MARK: Haptics

    @Test func startHapticPlaysOnceBeforeTheMicrophoneOpens() async {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        composer.voiceRecorder = recorder
        var events: [String] = []
        composer.playRecordingStartHaptic = { events.append("haptic") }
        recorder.onStart = { events.append("microphone") }
        await composer.startVoiceRecording()
        // Already recording: nothing starts, nothing is felt.
        await composer.startVoiceRecording()
        #expect(events == ["haptic", "microphone"])
        composer.deleteVoiceRecording()
    }

    @Test func builtInRecorderAllowsHapticsOnlyWhileRecording() throws {
        let session = AVAudioSession.sharedInstance()
        let before = session.allowHapticsAndSystemSoundsDuringRecording
        let recorder = AudioRecorder()
        try recorder.prepareSession()
        #expect(session.allowHapticsAndSystemSoundsDuringRecording)
        // Resuming after a pause prepares again; the app's setting is still remembered.
        try recorder.prepareSession()
        recorder.endSession()
        #expect(session.allowHapticsAndSystemSoundsDuringRecording == before)
    }

    // MARK: Interruptions

    private func interrupt(_ type: AVAudioSession.InterruptionType = .began) {
        NotificationCenter.default.post(
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue]
        )
    }

    private func enterBackground() {
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<80 where !condition() {
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    private func isPaused(_ composer: ComposerViewModel) -> Bool {
        if case .paused = composer.voiceState { true } else { false }
    }

    private func isPreview(_ composer: ComposerViewModel) -> Bool {
        if case .preview = composer.voiceState { true } else { false }
    }

    private func pausingRecorder() -> FakeRecorder {
        let recorder = FakeRecorder()
        recorder.pauses = true
        return recorder
    }

    @Test func interruptionPausesAndNeverResumes() async throws {
        let composer = makeComposer()
        let recorder = pausingRecorder()
        composer.voiceRecorder = recorder
        await composer.startVoiceRecording()
        recorder.time = 2
        interrupt()
        try await wait { isPaused(composer) }
        guard case .paused(let message) = composer.voiceState else {
            Issue.record("expected a pause, got \(composer.voiceState)")
            return
        }
        #expect(message.duration == 2)

        interrupt(.ended)
        try await Task.sleep(for: .milliseconds(100))
        #expect(isPaused(composer))
        #expect(recorder.resumed == 0)
        composer.deleteVoiceRecording()
    }

    @Test func enteringTheBackgroundPauses() async throws {
        let composer = makeComposer()
        composer.voiceRecorder = pausingRecorder()
        await composer.startVoiceRecording()
        enterBackground()
        try await wait { isPaused(composer) }
        #expect(isPaused(composer))
        composer.deleteVoiceRecording()
    }

    @Test func theEndOfAnInterruptionDoesNotPause() async throws {
        let composer = makeComposer()
        let recorder = pausingRecorder()
        composer.voiceRecorder = recorder
        await composer.startVoiceRecording()
        interrupt(.ended)
        try await Task.sleep(for: .milliseconds(100))
        #expect(composer.voiceState == .recording)
        #expect(recorder.paused == 0)
        composer.deleteVoiceRecording()
    }

    @Test func interruptionStopsARecorderThatCantPause() async throws {
        let composer = makeComposer()
        let recorder = FakeRecorder()
        composer.voiceRecorder = recorder
        await composer.startVoiceRecording()
        interrupt()
        try await wait { isPreview(composer) }
        #expect(isPreview(composer))
        #expect(recorder.stopped)
        #expect(!composer.isVoiceRecordingLocked)
        composer.deleteVoiceRecording()
    }

    @Test func resumingAHeldRecordingIsHandsFree() async throws {
        let composer = makeComposer()
        composer.voiceRecorder = pausingRecorder()
        composer.voiceRecordingGesture = .hold
        await composer.startVoiceRecording()
        composer.isVoiceHoldShown = true
        #expect(!composer.isVoiceRecordingHandsFree)
        interrupt()
        try await wait { isPaused(composer) }
        await composer.resumeVoiceRecording()
        #expect(composer.voiceState == .recording)
        #expect(composer.isVoiceRecordingHandsFree)
        #expect(!composer.isVoiceHoldShown)

        // The resumed recording is watched, too.
        interrupt()
        try await wait { isPaused(composer) }
        #expect(isPaused(composer))
        composer.deleteVoiceRecording()
    }

    @Test func liftingTheFingerSendsOnlyWhatIsStillHeld() async throws {
        let composer = makeComposer()
        let recorder = pausingRecorder()
        composer.voiceRecorder = recorder
        var sent = 0
        composer.onSend = { _ in sent += 1 }

        // The finger lifts while the recorder is still pausing, and once more when it has.
        recorder.whilePausing = { await composer.sendHeldVoiceRecording() }
        await composer.startVoiceRecording()
        interrupt()
        try await wait { isPaused(composer) }
        await composer.sendHeldVoiceRecording()
        #expect(isPaused(composer))
        #expect(sent == 0)
        composer.deleteVoiceRecording()

        await composer.startVoiceRecording()
        await composer.sendHeldVoiceRecording()
        #expect(sent == 1)
        #expect(composer.voiceState == .idle)
    }

    @Test func nothingIsHandledWhenIdle() async throws {
        let composer = makeComposer()
        let recorder = pausingRecorder()
        composer.voiceRecorder = recorder
        interrupt()
        enterBackground()
        await composer.startVoiceRecording()
        composer.deleteVoiceRecording()
        interrupt()
        enterBackground()
        try await Task.sleep(for: .milliseconds(100))
        #expect(composer.voiceState == .idle)
        #expect(recorder.paused == 0)
        #expect(!recorder.stopped)
    }

    @Test func aCallThatAlsoHidesTheAppPausesOnce() async throws {
        let composer = makeComposer()
        let recorder = pausingRecorder()
        recorder.whilePausing = { try? await Task.sleep(for: .milliseconds(100)) }
        composer.voiceRecorder = recorder
        await composer.startVoiceRecording()
        interrupt()
        enterBackground()
        try await wait { isPaused(composer) }
        #expect(isPaused(composer))
        #expect(recorder.paused == 1)
        #expect(!recorder.cancelled)
        composer.deleteVoiceRecording()
    }

    @Test func deletingWhilePausingStaysDeleted() async {
        let composer = makeComposer()
        let recorder = pausingRecorder()
        recorder.whilePausing = { composer.deleteVoiceRecording() }
        composer.voiceRecorder = recorder
        await composer.startVoiceRecording()
        await composer.pauseVoiceRecording()
        #expect(composer.voiceState == .idle)
        #expect(composer.voiceError == nil)
    }

    // MARK: Built-in recorder

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func writeTone(to url: URL, seconds: Double) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let frames = AVAudioFrameCount(44_100 * seconds)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let samples = try #require(buffer.floatChannelData)[0]
        for frame in 0..<Int(frames) { samples[frame] = sin(Float(frame) * 0.06) * 0.3 }
        try file.write(from: buffer)
    }

    /// A segment being recorded, without a microphone.
    private func segment(_ name: String, in directory: URL, seconds: Double) throws -> StubAudioRecorder {
        let url = directory.appendingPathComponent(name)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1]
        let segment = try StubAudioRecorder(url: url, settings: settings)
        segment.time = seconds
        try writeTone(to: url, seconds: seconds)
        return segment
    }

    @Test func durationSurvivesTheSystemStoppingTheRecorder() async throws {
        let recorder = AudioRecorder()
        let segment = try segment("a.m4a", in: makeDirectory(), seconds: 0.6)
        recorder.recorder = segment
        #expect(recorder.currentTime == 0.6)
        segment.time = 0
        #expect(recorder.currentTime == 0.6)
        #expect(try await recorder.pause().duration == 0.6)
        #expect(recorder.currentTime == 0.6)
        recorder.cancel()
        #expect(recorder.currentTime == 0)
    }

    @Test func audioIsKeptWhenJoiningFails() async throws {
        let directory = try makeDirectory()
        let recorder = AudioRecorder(directory: directory)
        let composer = makeComposer()
        composer.voiceRecorder = recorder
        var sent: [ComposerMessage] = []
        composer.onSend = { sent.append($0) }
        recorder.recorder = try segment("a.m4a", in: directory, seconds: 0.6)
        let paused = try await recorder.pause()
        composer.voiceState = .paused(paused)

        let second = directory.appendingPathComponent("b.m4a")
        recorder.recorder = try segment("b.m4a", in: directory, seconds: 0.9)
        try Data("unreadable".utf8).write(to: second)
        await composer.stopAndSendVoiceRecording()
        #expect(sent.isEmpty)
        #expect(composer.voiceError != nil)
        #expect(isPaused(composer))
        #expect(FileManager.default.fileExists(atPath: paused.fileURL.path))
        #expect(FileManager.default.fileExists(atPath: second.path))

        // Joining works again: sending retries it with everything recorded.
        try writeTone(to: second, seconds: 0.9)
        await composer.stopAndSendVoiceRecording()
        guard case .voice(let voice, _) = try #require(sent.first) else {
            Issue.record("expected a voice message")
            return
        }
        #expect(voice.duration == 1.5)
        let duration = try await AVURLAsset(url: voice.fileURL).load(.duration).seconds
        #expect(abs(duration - 1.5) < 0.15, "\(duration)")
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 1)
    }

    // MARK: Audio session

    @Test func recordingAllowsBluetoothMicrophones() throws {
        let recorder = AudioRecorder()
        try recorder.prepareSession()
        defer { recorder.endSession() }
        let session = AVAudioSession.sharedInstance()
        #expect(session.category == .playAndRecord)
        #expect(session.categoryOptions.contains([.allowBluetoothHFP, .defaultToSpeaker]))
    }

    @Test func pausingReleasesTheSessionAndHaptics() async throws {
        let shared = AVAudioSession.sharedInstance()
        let before = shared.allowHapticsAndSystemSoundsDuringRecording
        let recorder = AudioRecorder()
        var changes: [Bool] = []
        recorder.session.setActive = { changes.append($0) }
        recorder.recorder = try segment("a.m4a", in: makeDirectory(), seconds: 0.6)
        try recorder.prepareSession()
        try recorder.session.activate()
        _ = try await recorder.pause()
        #expect(changes == [true, false])
        #expect(shared.allowHapticsAndSystemSoundsDuringRecording == before)
        // Not the recorder's any more, so stopping leaves it alone.
        _ = try await recorder.stop()
        #expect(changes == [true, false])
    }

    @Test func playerReleasesOnlyASessionItActivated() async throws {
        let url = try makeDirectory().appendingPathComponent("a.m4a")
        try writeTone(to: url, seconds: 0.3)
        let player = VoicePlayer()
        var changes: [Bool] = []
        player.session.setActive = { changes.append($0) }
        player.load(url)
        player.stop()
        #expect(changes.isEmpty)

        player.togglePlayback()
        #expect(changes == [true])
        player.stop()
        #expect(changes == [true, false])

        // Played to the end.
        player.load(url)
        player.togglePlayback()
        try await wait { !player.isPlaying }
        #expect(changes == [true, false, true, false])
    }
}
#endif
