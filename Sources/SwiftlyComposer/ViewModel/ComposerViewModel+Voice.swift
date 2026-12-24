#if canImport(UIKit)
import UIKit

extension ComposerViewModel {
    /// Starts recording a voice message with ``voiceRecorder``.
    public func startVoiceRecording() async {
        guard let voiceRecorder, voiceState == .idle else { return }
        // Before the microphone opens: iOS silences haptics while recording unless the
        // recorder's audio session allows them, and this way it isn't recorded either.
        playRecordingStartHaptic()
        do {
            try await voiceRecorder.start()
        } catch {
            report(error)
            return
        }
        // A voice message has no text to format.
        isFormattingToolbarVisible = false
        voiceElapsed = 0
        voiceLevels = []
        voiceState = .recording
        startSampling()
    }

    /// Whether the recording can be paused and continued, rather than only stopped.
    public var canPauseVoiceRecording: Bool {
        voiceRecorder?.supportsPausing == true
    }

    /// Whether the recording shows the hands-free controls (delete, pause, send)
    /// rather than following a held finger.
    public var isVoiceRecordingHandsFree: Bool {
        switch voiceState {
        case .idle: false
        case .recording: voiceRecordingGesture == .tap || isVoiceRecordingLocked
        case .paused, .preview: true
        }
    }

    /// Pauses so the recording so far can be listened to; stops instead when
    /// the recorder can't pause. Happens by itself when a phone call interrupts
    /// recording or the app enters the background.
    public func pauseVoiceRecording() async {
        guard let voiceRecorder, voiceState == .recording, !isFinishingVoiceRecording else { return }
        // No finger holds the recording from here on, also after resuming.
        isVoiceRecordingLocked = true
        isVoiceHoldShown = false
        guard voiceRecorder.supportsPausing else {
            await stopVoiceRecording()
            return
        }
        let ticker = voiceTicker
        ticker?.cancel()
        voiceCancelProgress = 0
        voiceLockProgress = 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        do {
            let message = try await withBackgroundTime("Pausing a voice message") { try await voiceRecorder.pause() }
            guard isCurrent(ticker, .recording, discarding: message) else { return }
            voicePlayer.load(message.fileURL)
            voiceState = .paused(message)
        } catch {
            guard isCurrent(ticker, .recording) else { return }
            report(error)
            if keepUnjoinedRecording(error) { return }
            voiceRecorder.cancel()
            resetVoiceRecording()
        }
    }

    /// Continues a paused recording.
    public func resumeVoiceRecording() async {
        guard let voiceRecorder, case .paused = voiceState else { return }
        voicePlayer.stop()
        do {
            try await voiceRecorder.resume()
        } catch {
            report(error)
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        voiceState = .recording
        startSampling()
    }

    /// Stops recording and shows the finished message, which can't be continued.
    public func stopVoiceRecording() async {
        guard let voiceRecorder, !isFinishingVoiceRecording else { return }
        let state = voiceState
        switch state {
        case .recording, .paused: break
        case .idle, .preview: return
        }
        let ticker = voiceTicker
        ticker?.cancel()
        voiceCancelProgress = 0
        voiceLockProgress = 0
        voicePlayer.stop()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        do {
            let message = try await withBackgroundTime("Finishing a voice message") { try await voiceRecorder.stop() }
            guard isCurrent(ticker, state, discarding: message) else { return }
            voicePlayer.load(message.fileURL)
            isVoiceRecordingLocked = false
            voiceState = .preview(message)
        } catch {
            guard isCurrent(ticker, state) else { return }
            report(error)
            if keepUnjoinedRecording(error) { return }
            resetVoiceRecording()
        }
    }

    /// Finishes the recording (recording or paused) and sends it.
    public func stopAndSendVoiceRecording() async {
        await stopAndSendVoiceRecording(.standard)
    }

    /// Finishes the recording and sends it silently or later; see ``send(_:)``.
    public func stopAndSendVoiceRecording(_ delivery: ComposerDelivery) async {
        guard delivery == .standard || canDeliver else { return }
        switch voiceState {
        case .recording, .paused:
            await stopVoiceRecording()
            if case .preview = voiceState { send(delivery) }
        case .preview:
            send(delivery)
        case .idle:
            break
        }
    }

    /// Sends the held recording when the finger lifts, unless it was locked,
    /// paused or stopped meanwhile.
    func sendHeldVoiceRecording() async {
        guard voiceState == .recording, !isVoiceRecordingLocked else { return }
        await stopAndSendVoiceRecording()
    }

    /// Cancels the recording or deletes the recorded message.
    public func deleteVoiceRecording() {
        voiceTicker?.cancel()
        voicePlayer.stop()
        switch voiceState {
        case .recording:
            voiceRecorder?.cancel()
        case .paused(let message):
            voiceRecorder?.cancel()
            try? FileManager.default.removeItem(at: message.fileURL)
        case .preview(let message):
            try? FileManager.default.removeItem(at: message.fileURL)
        case .idle:
            break
        }
        resetVoiceRecording()
    }

    /// Keeps a held recording going without the finger (slide up to lock).
    public func lockVoiceRecording() {
        guard voiceState == .recording, !isVoiceRecordingLocked else { return }
        isVoiceRecordingLocked = true
        isVoiceHoldShown = false
        voiceCancelProgress = 0
        voiceLockProgress = 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - Transcription

    /// Turns the paused or finished recording into text with ``voiceTranscriber``.
    public func transcribeVoiceRecording() {
        runTranscription(.transcribing) { transcriber, file, locale in
            .finished(try await transcriber.transcribe(file, locale: locale))
        }
    }

    /// Downloads the language the transcription lacked, then transcribes.
    public func downloadVoiceTranscriptionLanguage() {
        runTranscription(.downloading) { transcriber, _, locale in
            try await transcriber.installModel(for: locale)
            return nil
        }
    }

    /// Shows `state` while `work` runs, then its result, or transcribes if it has none.
    private func runTranscription(
        _ state: VoiceTranscriptionState,
        _ work: @escaping (any VoiceTranscribing, URL, Locale) async throws -> VoiceTranscriptionState?
    ) {
        guard let voiceTranscriber, !isSendingVoiceMessage else { return }
        let file: URL
        switch voiceState {
        case .paused(let message), .preview(let message): file = message.fileURL
        case .idle, .recording: return
        }
        voiceTranscriptionTask?.cancel()
        voiceTranscription = state
        let locale = voiceTranscriptionLocale
        voiceTranscriptionTask = Task { [weak self] in
            let result: VoiceTranscriptionState?
            do {
                result = try await work(voiceTranscriber, file, locale)
            } catch is CancellationError {
                result = VoiceTranscriptionState.none
            } catch {
                result = .failed(error as? VoiceTranscriptionError ?? .failed(error.localizedDescription))
            }
            // Cancelled: the state belongs to another recording by now.
            guard let self, !Task.isCancelled else { return }
            if let result { voiceTranscription = result } else { transcribeVoiceRecording() }
        }
    }

    func resetVoiceTranscription() {
        voiceTranscriptionTask?.cancel()
        voiceTranscriptionTask = nil
        if voiceTranscription != .none { voiceTranscription = .none }
    }

    // MARK: - Private

    /// Follows the recording until it is paused, stopped or deleted, and pauses
    /// it when it is interrupted.
    private func startSampling() {
        voiceTicker?.cancel()
        let interruptions = VoiceInterruptionObserver { [weak self] in
            await self?.pauseVoiceRecording()
        }
        voiceTicker = Task { [weak self] in
            // Observes for as long as this task runs.
            defer { withExtendedLifetime(interruptions) {} }
            while true {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self else { return }
                self.sampleRecording()
            }
        }
    }

    private func sampleRecording() {
        guard let voiceRecorder, voiceState == .recording else { return }
        voiceElapsed = voiceRecorder.currentTime
        voiceLevels.append(voiceRecorder.sampleLevel())
        if voiceLevels.count > 400 { voiceLevels.removeFirst(voiceLevels.count - 400) }
        if voiceElapsed >= maximumVoiceMessageDuration {
            // In its own task: stopping cancels the one that samples, which would fail joining the audio.
            Task { await stopVoiceRecording() }
        }
    }

    /// Whether the recorder is already pausing or stopping. A phone call that also
    /// sends the app to the background interrupts twice.
    private var isFinishingVoiceRecording: Bool {
        voiceState == .recording && voiceTicker?.isCancelled == true
    }

    /// Whether the recording is still as it was when the recorder was asked to pause
    /// or stop. If it was deleted meanwhile, `message` is deleted, too.
    private func isCurrent(_ ticker: Task<Void, Never>?, _ state: VoiceRecordingState, discarding message: VoiceMessage? = nil) -> Bool {
        guard voiceTicker == ticker else {
            if let message { try? FileManager.default.removeItem(at: message.fileURL) }
            return false
        }
        return voiceState == state
    }

    /// Stays paused when the recorder still has the audio but couldn't join it,
    /// so sending can be tried again.
    private func keepUnjoinedRecording(_ error: any Error) -> Bool {
        guard let error = error as? UnjoinedRecordingError else { return false }
        voicePlayer.load(error.message.fileURL)
        isVoiceRecordingLocked = true
        voiceState = .paused(error.message)
        return true
    }

    private func resetVoiceRecording() {
        voiceTicker = nil
        isVoiceRecordingLocked = false
        isVoiceHoldShown = false
        voiceCancelProgress = 0
        voiceLockProgress = 0
        voiceState = .idle
    }

    private func report(_ error: any Error) {
        voiceError = (error as? VoiceRecordingError) ?? .failed(error.localizedDescription)
    }
}
#endif
