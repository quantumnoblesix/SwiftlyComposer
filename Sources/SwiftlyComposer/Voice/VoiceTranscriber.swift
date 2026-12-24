#if canImport(UIKit)
import Foundation
import Speech

/// Turns a voice message into text. ``OnDeviceVoiceTranscriber`` does it with the system's
/// speech recognition; provide your own to use another engine.
public protocol VoiceTranscribing: Sendable {
    /// Returns the words spoken in an audio file.
    /// - Parameters:
    ///   - fileURL: The recording, such as ``VoiceMessage/fileURL``.
    ///   - locale: The language spoken in it.
    ///
    /// Throws a ``VoiceTranscriptionError``, or `CancellationError` when the task is cancelled.
    func transcribe(_ fileURL: URL, locale: Locale) async throws -> String

    /// Downloads what a language needs, after ``VoiceTranscriptionError/modelNotInstalled(_:)``.
    /// Throws ``VoiceTranscriptionError/unavailable(_:)`` unless implemented.
    func installModel(for locale: Locale) async throws
}

extension VoiceTranscribing {
    public func installModel(for locale: Locale) async throws {
        throw VoiceTranscriptionError.unavailable(locale)
    }
}

public enum VoiceTranscriptionError: Error, Hashable, Sendable {
    /// The app's Info.plist has no `NSSpeechRecognitionUsageDescription`, without which iOS
    /// stops the app when it asks for permission. For the developer, not the user.
    case missingUsageDescription
    /// The user, or a restriction on the device, doesn't allow speech recognition.
    case permissionDenied
    /// The device can't recognise this language by itself.
    case unavailable(Locale)
    /// The device can recognise this language once its model is downloaded; see
    /// ``OnDeviceVoiceTranscriber/installModel(for:)``.
    case modelNotInstalled(Locale)
    /// Nobody speaks in the recording, or nothing could be understood.
    case noSpeech
    case failed(String)
}

/// Transcribes voice messages with Apple's Speech framework, only ever on the device: the
/// audio is never sent to a server. A language the device can't recognise by itself fails
/// with ``VoiceTranscriptionError/unavailable(_:)``.
///
/// ```swift
/// let text = try await OnDeviceVoiceTranscriber().transcribe(voice.fileURL, locale: .current)
/// ```
///
/// On iOS 26 and later it uses `SpeechAnalyzer`, whose language models are downloaded from
/// Apple. That never happens by itself: transcribing without the model throws
/// ``VoiceTranscriptionError/modelNotInstalled(_:)``, and ``installModel(for:)`` downloads it.
///
/// On iOS 18 it uses `SFSpeechRecognizer`, which asks the user for permission and needs
/// `NSSpeechRecognitionUsageDescription` in the app's Info.plist. Its languages come with
/// the system's dictation.
public struct OnDeviceVoiceTranscriber: VoiceTranscribing {
    /// Whether a language can be transcribed on this device.
    public enum Availability: Hashable, Sendable {
        case available
        /// After ``installModel(for:)``.
        case needsModel
        case unavailable
    }

    private let backend: any SpeechBackend
    private let permission: SpeechPermission

    public init() {
        if #available(iOS 26.0, *) {
            self.init(backend: AnalyzerSpeechBackend(), permission: .system)
        } else {
            self.init(backend: RecognizerSpeechBackend(), permission: .system)
        }
    }

    init(backend: any SpeechBackend, permission: SpeechPermission) {
        self.backend = backend
        self.permission = permission
    }

    /// Whether a language can be transcribed, to offer it only where it works. Never asks for permission.
    public func availability(for locale: Locale) async -> Availability {
        if backend.needsPermission, !permission.hasUsageDescription() { return .unavailable }
        return await backend.availability(for: locale)
    }

    /// Downloads the model of a language from Apple, which can be large. Apple learns the
    /// language, and nothing about any message. Does nothing if the model is there already.
    public func installModel(for locale: Locale) async throws {
        try await reportingErrors {
            switch await backend.availability(for: locale) {
            case .available: return
            case .needsModel: try await backend.installModel(for: locale)
            case .unavailable: throw VoiceTranscriptionError.unavailable(locale)
            }
        }
    }

    public func transcribe(_ fileURL: URL, locale: Locale) async throws -> String {
        try await reportingErrors {
            if backend.needsPermission, !permission.hasUsageDescription() {
                throw VoiceTranscriptionError.missingUsageDescription
            }
            // Checked first, so nobody is asked for permission in vain.
            switch await backend.availability(for: locale) {
            case .available: break
            case .needsModel: throw VoiceTranscriptionError.modelNotInstalled(locale)
            case .unavailable: throw VoiceTranscriptionError.unavailable(locale)
            }
            try Task.checkCancellation()
            if backend.needsPermission {
                guard await permission.request() else { throw VoiceTranscriptionError.permissionDenied }
                try Task.checkCancellation()
            }
            let text = try await backend.recognize(fileURL, locale: locale)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw VoiceTranscriptionError.noSpeech }
            return text
        }
    }

    /// Turns every error into a `VoiceTranscriptionError`, or `CancellationError` once cancelled.
    private func reportingErrors<Value>(_ body: () async throws -> Value) async throws -> Value {
        do {
            let value = try await body()
            try Task.checkCancellation()
            return value
        } catch {
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            if let error = error as? VoiceTranscriptionError { throw error }
            throw VoiceTranscriptionError.failed(error.localizedDescription)
        }
    }
}

/// The strings of voice transcription, in English by default.
public struct VoiceTranscriptionStrings: Hashable, Sendable {
    /// The button that transcribes a voice message.
    public var transcribe = "Transcribe"
    public var transcribing = "Transcribing"
    /// The button that downloads a language.
    public var download = "Download language"
    public var downloading = "Downloading language"
    public var permissionDenied = "Allow speech recognition in Settings to transcribe voice messages."
    public var unavailable = "This device can't transcribe this language."
    public var modelNotInstalled = "Download this language to transcribe voice messages in it."
    public var noSpeech = "No speech was recognised."
    public var failed = "The voice message couldn't be transcribed. Try again."

    public init() {}

    /// What to tell the user about an error, or `nil` when the transcription was cancelled.
    public func message(for error: any Error) -> String? {
        if error is CancellationError { return nil }
        return switch error as? VoiceTranscriptionError {
        case .permissionDenied: permissionDenied
        case .unavailable: unavailable
        case .modelNotInstalled: modelNotInstalled
        case .noSpeech: noSpeech
        case .missingUsageDescription, .failed, nil: failed
        }
    }
}
#endif
