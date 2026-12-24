#if canImport(UIKit)
import AVFoundation
import Foundation

/// Records voice messages as mono AAC (`.m4a`) with AVFoundation. Pausing
/// finishes a segment; resuming starts another, and the segments are joined
/// into one file.
@MainActor
public final class AudioRecorder: VoiceMessageRecorder {
    private let directory: URL
    /// Records the current segment; `nil` while paused. Replaced in tests.
    var recorder: AVAudioRecorder?
    /// Finished segments, oldest first.
    private var segments: [URL] = []
    private var finishedDuration: TimeInterval = 0
    /// The last known length of the current segment.
    private var segmentDuration: TimeInterval = 0
    private var levels: [Float] = []
    /// The app's own setting, put back when recording ends.
    private var allowedHapticsBefore: Bool?
    let session = AudioSessionHold()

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
        updateSegmentDuration()
        return finishedDuration + segmentDuration
    }

    public var supportsPausing: Bool { true }

    public func pause() async throws -> VoiceMessage {
        finishSegment()
        // Other apps' audio may play until recording continues.
        endSession()
        return message(at: try await joinSegments())
    }

    public func resume() async throws {
        guard recorder == nil, !segments.isEmpty else { return }
        try startSegment()
    }

    public func stop() async throws -> VoiceMessage {
        finishSegment()
        endSession()
        guard !segments.isEmpty else { throw VoiceRecordingError.failed("Nothing is being recorded.") }
        let result = message(at: try await joinSegments())
        segments = []
        finishedDuration = 0
        return result
    }

    public func cancel() {
        recorder?.stop()
        recorder?.deleteRecording()
        recorder = nil
        segmentDuration = 0
        discardSegments()
        endSession()
    }

    // MARK: - Segments

    /// Sets the audio session up for recording, with haptics allowed meanwhile.
    func prepareSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
        if allowedHapticsBefore == nil {
            allowedHapticsBefore = session.allowHapticsAndSystemSoundsDuringRecording
        }
        // Only a nicety: recording goes on without it.
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
    }

    /// Puts the app's haptics setting back and releases the audio session.
    func endSession() {
        if let allowedHapticsBefore {
            try? AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(allowedHapticsBefore)
        }
        allowedHapticsBefore = nil
        session.release()
    }

    private func startSegment() throws {
        do {
            try prepareSession()
            try session.activate()
            recorder = try makeRecorder()
            segmentDuration = 0
        } catch {
            endSession()
            throw error
        }
    }

    private func makeRecorder() throws -> AVAudioRecorder {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        let recorder = try AVAudioRecorder(url: newFileURL(), settings: settings)
        recorder.isMeteringEnabled = true
        guard recorder.record() else {
            recorder.deleteRecording()
            throw VoiceRecordingError.failed("The recorder could not start.")
        }
        return recorder
    }

    /// Once the system has stopped the recorder, its time can read 0: keep the last one.
    private func updateSegmentDuration() {
        guard let recorder else { return }
        segmentDuration = max(segmentDuration, recorder.currentTime)
    }

    private func finishSegment() {
        guard let recorder else { return }
        updateSegmentDuration()
        recorder.stop()
        if segmentDuration > 0 || segments.isEmpty {
            segments.append(recorder.url)
        } else {
            // Paused again before anything was recorded; an empty file can't be joined.
            recorder.deleteRecording()
        }
        finishedDuration += segmentDuration
        segmentDuration = 0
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

    /// Joins the segments into one file, which replaces them; a single segment is
    /// returned as is. When joining fails the segments are kept, so that pausing
    /// or stopping again retries.
    private func joinSegments() async throws -> URL {
        let files = segments
        guard let first = files.first else { throw VoiceRecordingError.failed("Nothing was recorded.") }
        guard files.count > 1 else { return first }
        var failure: (any Error)?
        // Joining fails when the app is suspended meanwhile, and works once it is back.
        for _ in 0..<2 {
            let output = newFileURL()
            failure = nil
            do {
                try await Self.join(files, into: output)
            } catch {
                failure = error
            }
            guard segments == files, recorder == nil else {
                // Deleted or continued meanwhile.
                try? FileManager.default.removeItem(at: output)
                throw CancellationError()
            }
            if failure == nil {
                for file in files { try? FileManager.default.removeItem(at: file) }
                segments = [output]
                return output
            }
            try? FileManager.default.removeItem(at: output)
        }
        throw UnjoinedRecordingError(message: message(at: first), reason: failure?.localizedDescription)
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

/// The parts of a paused recording could not be joined. ``AudioRecorder`` still
/// has them all: it can be resumed, stopped again or cancelled.
struct UnjoinedRecordingError: LocalizedError {
    /// The recording as if paused, though its file only holds the first part.
    let message: VoiceMessage
    let reason: String?

    var errorDescription: String? { reason }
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
    /// Held only while playing, so other apps' audio continues afterwards.
    @ObservationIgnored let session = AudioSessionHold()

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
            session.release()
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? session.activate()
            player.play()
            isPlaying = true
            ticker?.cancel()
            ticker = Task { [weak self, session] in
                while true {
                    try? await Task.sleep(for: .milliseconds(33))
                    guard !Task.isCancelled else { return }
                    guard let self else {
                        // The composer went away while playing.
                        session.release()
                        return
                    }
                    self.tick()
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
        session.release()
        isPlaying = false
        progress = 0
    }

    private func tick() {
        guard let player else { return }
        if player.isPlaying {
            progress = player.duration > 0 ? player.currentTime / player.duration : 0
        } else {
            // Played to the end, or interrupted.
            stop()
        }
    }
}
#endif
