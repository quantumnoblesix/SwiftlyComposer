#if canImport(UIKit)
import AVFoundation
import Foundation

/// Records voice messages as mono AAC (`.m4a`) with AVFoundation.
@MainActor
public final class AudioRecorder: VoiceMessageRecorder {
    private let directory: URL
    private var recorder: AVAudioRecorder?
    private var levels: [Float] = []

    /// - Parameter directory: Where recordings are written; the temporary directory by default.
    public init(directory: URL = FileManager.default.temporaryDirectory) {
        self.directory = directory
    }

    public func start() async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw VoiceRecordingError.permissionDenied
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)

        let url = directory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.isMeteringEnabled = true
        guard recorder.record() else {
            throw VoiceRecordingError.failed("The recorder could not start.")
        }
        self.recorder = recorder
        levels = []
    }

    public func sampleLevel() -> Float {
        guard let recorder else { return 0 }
        recorder.updateMeters()
        let level = Waveform.normalized(decibels: recorder.averagePower(forChannel: 0))
        levels.append(level)
        return level
    }

    public var currentTime: TimeInterval {
        recorder?.currentTime ?? 0
    }

    public func stop() async throws -> VoiceMessage {
        guard let recorder else { throw VoiceRecordingError.failed("Nothing is being recorded.") }
        let duration = recorder.currentTime
        recorder.stop()
        self.recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        return VoiceMessage(
            fileURL: recorder.url,
            duration: duration,
            waveform: Waveform.downsample(levels, to: 100),
            contentType: "audio/mp4"
        )
    }

    public func cancel() {
        recorder?.stop()
        recorder?.deleteRecording()
        recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Plays a recorded voice message for preview.
@MainActor
@Observable
final class VoicePlayer {
    private(set) var isPlaying = false
    /// Playback position between 0 and 1.
    private(set) var progress: Double = 0
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var ticker: Task<Void, Never>?

    func load(_ url: URL) {
        stop()
        player = try? AVAudioPlayer(contentsOf: url)
        player?.prepareToPlay()
        progress = 0
    }

    func togglePlayback() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            ticker?.cancel()
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            player.play()
            isPlaying = true
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(33))
                    self?.tick()
                }
            }
        }
    }

    func seek(to fraction: Double) {
        guard let player else { return }
        player.currentTime = player.duration * min(1, max(0, fraction))
        progress = min(1, max(0, fraction))
    }

    func stop() {
        player?.stop()
        ticker?.cancel()
        isPlaying = false
        progress = 0
    }

    private func tick() {
        guard let player else { return }
        if player.isPlaying {
            progress = player.duration > 0 ? player.currentTime / player.duration : 0
        } else {
            isPlaying = false
            progress = 0
            ticker?.cancel()
        }
    }
}
#endif
