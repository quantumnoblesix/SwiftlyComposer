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
    /// the recorder can't pause.
    public func pauseVoiceRecording() async {
        guard let voiceRecorder, voiceState == .recording else { return }
        guard voiceRecorder.supportsPausing else {
            await stopVoiceRecording()
            return
        }
        voiceTicker?.cancel()
        voiceCancelProgress = 0
        voiceLockProgress = 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        do {
            let message = try await voiceRecorder.pause()
            voicePlayer.load(message.fileURL)
            voiceState = .paused(message)
        } catch {
            report(error)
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
        guard let voiceRecorder else { return }
        switch voiceState {
        case .recording, .paused: break
        case .idle, .preview: return
        }
        voiceTicker?.cancel()
        voiceCancelProgress = 0
        voiceLockProgress = 0
        voicePlayer.stop()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        do {
            let message = try await voiceRecorder.stop()
            voicePlayer.load(message.fileURL)
            isVoiceRecordingLocked = false
            voiceState = .preview(message)
        } catch {
            report(error)
            resetVoiceRecording()
        }
    }

    /// Finishes the recording (recording or paused) and sends it.
    public func stopAndSendVoiceRecording() async {
        switch voiceState {
        case .recording, .paused:
            await stopVoiceRecording()
            if case .preview = voiceState { send() }
        case .preview:
            send()
        case .idle:
            break
        }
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

    // MARK: - Private

    private func startSampling() {
        voiceTicker?.cancel()
        voiceTicker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                await self?.sampleRecording()
            }
        }
    }

    private func sampleRecording() async {
        guard let voiceRecorder, voiceState == .recording else { return }
        voiceElapsed = voiceRecorder.currentTime
        voiceLevels.append(voiceRecorder.sampleLevel())
        if voiceLevels.count > 400 { voiceLevels.removeFirst(voiceLevels.count - 400) }
        if voiceElapsed >= maximumVoiceMessageDuration {
            await stopVoiceRecording()
        }
    }

    private func resetVoiceRecording() {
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
