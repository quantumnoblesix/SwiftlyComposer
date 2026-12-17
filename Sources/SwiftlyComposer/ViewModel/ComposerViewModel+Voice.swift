#if canImport(UIKit)
import UIKit

extension ComposerViewModel {
    /// Starts recording a voice message with ``voiceRecorder``.
    public func startVoiceRecording() async {
        guard let voiceRecorder, voiceState == .idle else { return }
        do {
            try await voiceRecorder.start()
        } catch let error as VoiceRecordingError {
            voiceError = error
            return
        } catch {
            voiceError = .failed(error.localizedDescription)
            return
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        voiceElapsed = 0
        voiceLevels = []
        voiceState = .recording
        voiceTicker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                await self?.sampleRecording()
            }
        }
    }

    /// Stops recording and shows the preview.
    public func stopVoiceRecording() async {
        guard let voiceRecorder, voiceState == .recording else { return }
        voiceTicker?.cancel()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        do {
            let message = try await voiceRecorder.stop()
            voicePlayer.load(message.fileURL)
            voiceState = .preview(message)
        } catch {
            voiceError = .failed(error.localizedDescription)
            voiceState = .idle
        }
    }

    /// Cancels the recording or deletes the previewed message.
    public func deleteVoiceRecording() {
        voiceTicker?.cancel()
        voicePlayer.stop()
        switch voiceState {
        case .recording:
            voiceRecorder?.cancel()
        case .preview(let message):
            try? FileManager.default.removeItem(at: message.fileURL)
        case .idle:
            break
        }
        voiceState = .idle
    }

    private func sampleRecording() async {
        guard let voiceRecorder, voiceState == .recording else { return }
        voiceElapsed = voiceRecorder.currentTime
        voiceLevels.append(voiceRecorder.sampleLevel())
        if voiceLevels.count > 120 { voiceLevels.removeFirst(voiceLevels.count - 120) }
        if voiceElapsed >= maximumVoiceMessageDuration {
            await stopVoiceRecording()
        }
    }
}
#endif
