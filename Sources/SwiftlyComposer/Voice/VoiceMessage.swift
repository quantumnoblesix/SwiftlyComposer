#if canImport(UIKit)
import Foundation

/// A recorded voice message, ready to send.
public struct VoiceMessage: Hashable, Sendable {
    /// The recording on disk.
    public var fileURL: URL
    public var duration: TimeInterval
    /// About a hundred levels between 0 and 1, to draw the message's waveform.
    public var waveform: [Float]
    /// The MIME type of the file, e.g. `audio/mp4` or `audio/ogg`.
    public var contentType: String

    public init(fileURL: URL, duration: TimeInterval, waveform: [Float], contentType: String) {
        self.fileURL = fileURL
        self.duration = duration
        self.waveform = waveform
        self.contentType = contentType
    }
}

/// Records voice messages for the composer. ``AudioRecorder`` records AAC
/// audio; apps that send another format (such as Ogg/Opus) provide their own.
@MainActor
public protocol VoiceMessageRecorder: AnyObject {
    /// Asks for microphone access if needed and starts recording.
    /// Throws ``VoiceRecordingError/permissionDenied`` without access.
    func start() async throws
    /// The input level between 0 and 1; called about twenty times a second while recording.
    func sampleLevel() -> Float
    /// How long the recording is so far.
    var currentTime: TimeInterval { get }
    /// Stops recording and returns the message.
    func stop() async throws -> VoiceMessage
    /// Stops recording and deletes it.
    func cancel()
}

public enum VoiceRecordingError: Error, Equatable {
    case permissionDenied
    case failed(String)
}

/// How the microphone button records.
public enum VoiceRecordingGesture: Sendable {
    /// Tap to start, tap to stop, then preview.
    case tap
    /// Hold to record and release to send; slide left to cancel, slide up to
    /// lock for hands-free recording (like WhatsApp and Telegram). A simple
    /// tap also records hands-free.
    case hold
}

/// What a custom microphone button shows; see ``ComposerBar/recordButton(_:)``.
public struct VoiceRecordButtonState: Hashable, Sendable {
    /// Whether the finger is holding the button to record.
    public var isHolding: Bool
    /// The input level between 0 and 1 while recording.
    public var level: Float
    /// While holding: how far the finger moved towards locking (0–1).
    public var lockProgress: Double
    /// While holding: how far the finger moved towards cancelling (0–1).
    public var cancelProgress: Double

    public init(isHolding: Bool = false, level: Float = 0, lockProgress: Double = 0, cancelProgress: Double = 0) {
        self.isHolding = isHolding
        self.level = level
        self.lockProgress = lockProgress
        self.cancelProgress = cancelProgress
    }
}

/// Where the composer is in recording a voice message.
public enum VoiceRecordingState: Equatable, Sendable {
    case idle
    case recording
    /// Recorded and waiting to be sent or deleted.
    case preview(VoiceMessage)
}

enum Waveform {
    /// Averages `levels` into `count` buckets (or pads short recordings).
    static func downsample(_ levels: [Float], to count: Int) -> [Float] {
        guard count > 0 else { return [] }
        guard !levels.isEmpty else { return Array(repeating: 0, count: count) }
        return (0..<count).map { bucket in
            let start = bucket * levels.count / count
            let end = max(start + 1, (bucket + 1) * levels.count / count)
            let slice = levels[min(start, levels.count - 1)..<min(end, levels.count)]
            return slice.reduce(0, +) / Float(slice.count)
        }
    }

    /// Maps a level in decibels (−160…0) to 0…1, treating −50 dB as silence.
    static func normalized(decibels: Float) -> Float {
        min(1, max(0, (decibels + 50) / 50))
    }
}
#endif
