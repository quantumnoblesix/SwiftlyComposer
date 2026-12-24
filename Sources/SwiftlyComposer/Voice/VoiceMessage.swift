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
    /// The words spoken in it, if the user had it transcribed before sending; see
    /// ``ComposerViewModel/voiceTranscriber``.
    public var transcript: String?

    public init(fileURL: URL, duration: TimeInterval, waveform: [Float], contentType: String, transcript: String? = nil) {
        self.fileURL = fileURL
        self.duration = duration
        self.waveform = waveform
        self.contentType = contentType
        self.transcript = transcript
    }
}

/// Records voice messages for the composer. ``AudioRecorder`` records AAC
/// audio; apps that send another format (such as Ogg/Opus) provide their own.
@MainActor
public protocol VoiceMessageRecorder: AnyObject {
    /// Asks for microphone access if needed and starts recording.
    ///
    /// iOS silences haptics while the microphone is in use. To feel the composer's
    /// haptics for pausing, locking and cancelling, call
    /// `setAllowHapticsAndSystemSoundsDuringRecording(true)` on your audio session,
    /// as ``AudioRecorder`` does.
    ///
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

    /// Whether ``pause()`` and ``resume()`` work. Without them the composer
    /// offers stopping instead, after which the message can't be continued.
    var supportsPausing: Bool { get }
    /// Pauses and returns the recording so far, playable for listening before
    /// recording more. ``stop()`` may follow a pause.
    func pause() async throws -> VoiceMessage
    /// Continues recording into the same message after ``pause()``.
    func resume() async throws
}

extension VoiceMessageRecorder {
    public var supportsPausing: Bool { false }

    public func pause() async throws -> VoiceMessage {
        throw VoiceRecordingError.failed("This recorder can't pause.")
    }

    public func resume() async throws {
        throw VoiceRecordingError.failed("This recorder can't pause.")
    }
}

public enum VoiceRecordingError: Error, Equatable {
    case permissionDenied
    case failed(String)
    /// ``ComposerBar/onSendVoiceMessage(_:)-((VoiceMessage,ComposerMode)->Void)`` threw; the recording is kept to try again.
    case sendingFailed
}

/// How the microphone button records.
public enum VoiceRecordingGesture: Sendable {
    /// Tap to record hands-free: pause to listen, resume, delete or send.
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
    /// Paused: the recording so far can be listened to, continued, deleted or sent.
    case paused(VoiceMessage)
    /// Finished (stopped, or at the maximum duration) and waiting to be sent or deleted.
    case preview(VoiceMessage)
}

/// The transcription of the recording being listened to.
public enum VoiceTranscriptionState: Equatable, Sendable {
    case none
    case transcribing
    /// Downloading the model of the language.
    case downloading
    case finished(String)
    case failed(VoiceTranscriptionError)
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
