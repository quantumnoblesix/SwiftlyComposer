#if canImport(UIKit)
import AVFoundation
import Foundation

/// Records voice messages as mono AAC (`.m4a`) with AVFoundation. Pausing
/// finishes a segment; resuming starts another, and the segments are joined
/// into one file.
@MainActor
public final class AudioRecorder: VoiceMessageRecorder {
    private let directory: URL
    private var recorder: AVAudioRecorder?
    /// Finished segments, oldest first.
    private var segments: [URL] = []
    private var finishedDuration: TimeInterval = 0
    private var levels: [Float] = []
    /// The app's own setting, put back when recording ends.
    private var allowedHapticsBefore: Bool?

    /// - Parameter directory: Where recordings are written; the temporary directory by default.
    public init(directory: URL = FileManager.default.temporaryDirectory) {
        self.directory = directory
    }

    public func start() async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw VoiceRecordingError.permissionDenied
        }
        discardSegments()
        levels = []
        try startSegment()
    }

    public func sampleLevel() -> Float {
        guard let recorder else { return 0 }
        recorder.updateMeters()
        let level = Waveform.normalized(decibels: recorder.averagePower(forChannel: 0))
        levels.append(level)
        return level
    }

    public var currentTime: TimeInterval {
        finishedDuration + (recorder?.currentTime ?? 0)
    }

    public var supportsPausing: Bool { true }

    public func pause() async throws -> VoiceMessage {
        finishSegment()
        let file = try await joinSegments()
        segments = [file]
        return message(at: file)
    }

    public func resume() async throws {
        guard recorder == nil, !segments.isEmpty else { return }
        try startSegment()
    }

    public func stop() async throws -> VoiceMessage {
        finishSegment()
        guard !segments.isEmpty else { throw VoiceRecordingError.failed("Nothing is being recorded.") }
        let file = try await joinSegments()
        let result = message(at: file)
        segments = []
        finishedDuration = 0
        endSession()
        return result
    }

    public func cancel() {
        recorder?.stop()
        recorder?.deleteRecording()
        recorder = nil
        discardSegments()
        endSession()
    }

    // MARK: - Segments

    /// Sets the audio session up for recording, with haptics allowed meanwhile.
    func prepareSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        if allowedHapticsBefore == nil {
            allowedHapticsBefore = session.allowHapticsAndSystemSoundsDuringRecording
        }
        // Only a nicety: recording goes on without it.
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
    }

    func endSession() {
        let session = AVAudioSession.sharedInstance()
        if let allowedHapticsBefore {
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(allowedHapticsBefore)
        }
        allowedHapticsBefore = nil
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startSegment() throws {
        try prepareSession()
        try AVAudioSession.sharedInstance().setActive(true)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        let recorder = try AVAudioRecorder(url: newFileURL(), settings: settings)
        recorder.isMeteringEnabled = true
        guard recorder.record() else {
            throw VoiceRecordingError.failed("The recorder could not start.")
        }
        self.recorder = recorder
    }

    private func finishSegment() {
        guard let recorder else { return }
        finishedDuration += recorder.currentTime
        recorder.stop()
        segments.append(recorder.url)
        self.recorder = nil
    }

    private func discardSegments() {
        for segment in segments { try? FileManager.default.removeItem(at: segment) }
        segments = []
        finishedDuration = 0
    }

    private func message(at file: URL) -> VoiceMessage {
        VoiceMessage(fileURL: file, duration: finishedDuration, waveform: Waveform.downsample(levels, to: 100), contentType: "audio/mp4")
    }

    private func newFileURL() -> URL {
        directory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
    }

    /// Joins the segments into one file, deleting them; a single segment is returned as is.
    private func joinSegments() async throws -> URL {
        guard segments.count > 1 else {
            guard let only = segments.first else { throw VoiceRecordingError.failed("Nothing was recorded.") }
            return only
        }
        let output = newFileURL()
        try await Self.join(segments, into: output)
        for segment in segments { try? FileManager.default.removeItem(at: segment) }
        return output
    }

    /// Appends audio files one after another into an `.m4a` file.
    static func join(_ files: [URL], into output: URL) async throws {
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw VoiceRecordingError.failed("The recording could not be joined.")
        }
        var cursor = CMTime.zero
        for file in files {
            let asset = AVURLAsset(url: file)
            guard let source = try await asset.loadTracks(withMediaType: .audio).first else { continue }
            let duration = try await asset.load(.duration)
            try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: source, at: cursor)
            cursor = cursor + duration
        }
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw VoiceRecordingError.failed("The recording could not be joined.")
        }
        try await export.export(to: output, as: .m4a)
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
