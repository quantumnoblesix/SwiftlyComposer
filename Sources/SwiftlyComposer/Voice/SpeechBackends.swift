#if canImport(UIKit)
import AVFoundation
import Speech

/// One of the system's speech recognition APIs. Replaced in tests.
protocol SpeechBackend: Sendable {
    /// Whether the user has to allow speech recognition first.
    var needsPermission: Bool { get }
    func availability(for locale: Locale) async -> OnDeviceVoiceTranscriber.Availability
    func installModel(for locale: Locale) async throws
    func recognize(_ fileURL: URL, locale: Locale) async throws -> String
}

/// The user's permission for speech recognition. Replaced in tests.
struct SpeechPermission: Sendable {
    /// Asking without a usage description in the Info.plist would stop the app.
    var hasUsageDescription: @Sendable () -> Bool
    /// Asks the user unless they have answered before.
    var request: @Sendable () async -> Bool

    static let system = SpeechPermission(
        hasUsageDescription: {
            let description = Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") as? String
            return description?.isEmpty == false
        },
        request: {
            await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { @Sendable status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        }
    )
}

// MARK: - iOS 26 and later

/// `SpeechAnalyzer`, which always works on the device and needs no permission for files.
@available(iOS 26.0, *)
struct AnalyzerSpeechBackend: SpeechBackend {
    /// The two kinds of model: the newer one for conversations, and dictation's, which more
    /// devices and languages have.
    private enum Engine {
        case speech(SpeechTranscriber, Locale)
        case dictation(DictationTranscriber, Locale)

        var module: any SpeechModule {
            switch self {
            case .speech(let transcriber, _): transcriber
            case .dictation(let transcriber, _): transcriber
            }
        }

        var locale: Locale {
            switch self {
            case .speech(_, let locale), .dictation(_, let locale): locale
            }
        }

        /// Whether the model is on the device. The status alone doesn't tell: it is that of
        /// this app, which hasn't reserved what the system or another app installed.
        var isInstalled: Bool {
            get async {
                let installed = switch self {
                case .speech: await SpeechTranscriber.installedLocales
                case .dictation: await DictationTranscriber.installedLocales
                }
                if installed.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }) { return true }
                return await AssetInventory.status(forModules: [module]) == .installed
            }
        }

        /// The whole text, once the analysis has finished.
        func text() async throws -> String {
            var text = ""
            switch self {
            case .speech(let transcriber, _):
                for try await result in transcriber.results where result.isFinal { text += String(result.text.characters) }
            case .dictation(let transcriber, _):
                for try await result in transcriber.results where result.isFinal { text += String(result.text.characters) }
            }
            return text
        }
    }

    let needsPermission = false

    /// The best engine for a language: one whose model is installed, or else one that could be.
    private func engine(for locale: Locale) async -> (engine: Engine, isInstalled: Bool)? {
        var engines: [Engine] = []
        if SpeechTranscriber.isAvailable, let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            engines.append(.speech(SpeechTranscriber(locale: supported, preset: .transcription), supported))
        }
        if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            engines.append(.dictation(DictationTranscriber(locale: supported, preset: .longDictation), supported))
        }
        var installable: Engine?
        for engine in engines {
            if await engine.isInstalled { return (engine, true) }
            if installable == nil, await AssetInventory.status(forModules: [engine.module]) != .unsupported { installable = engine }
        }
        return installable.map { ($0, false) }
    }

    func availability(for locale: Locale) async -> OnDeviceVoiceTranscriber.Availability {
        guard let found = await engine(for: locale) else { return .unavailable }
        return found.isInstalled ? .available : .needsModel
    }

    func installModel(for locale: Locale) async throws {
        guard let engine = await engine(for: locale)?.engine else { throw VoiceTranscriptionError.unavailable(locale) }
        try await AssetInventory.assetInstallationRequest(supporting: [engine.module])?.downloadAndInstall()
    }

    func recognize(_ fileURL: URL, locale: Locale) async throws -> String {
        guard let found = await engine(for: locale) else { throw VoiceTranscriptionError.unavailable(locale) }
        guard found.isInstalled else { throw VoiceTranscriptionError.modelNotInstalled(locale) }
        let engine = found.engine
        // Does nothing for a language this app has reserved before.
        try await AssetInventory.reserve(locale: engine.locale)
        let file = try AVAudioFile(forReading: fileURL)
        let analyzer = SpeechAnalyzer(modules: [engine.module])
        return try await withTaskCancellationHandler {
            async let text = engine.text()
            do {
                if let end = try await analyzer.analyzeSequence(from: file) {
                    try await analyzer.finalizeAndFinish(through: end)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
            } catch {
                // Ends the results, which are awaited when this scope is left.
                await analyzer.cancelAndFinishNow()
                throw error
            }
            return try await text
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }
}

// MARK: - iOS 18

/// `SFSpeechRecognizer`, held to recognition on the device.
struct RecognizerSpeechBackend: SpeechBackend {
    let needsPermission = true

    func availability(for locale: Locale) async -> OnDeviceVoiceTranscriber.Availability {
        recognizer(for: locale) == nil ? .unavailable : .available
    }

    /// The system downloads these models with its dictation languages.
    func installModel(for locale: Locale) async throws {
        throw VoiceTranscriptionError.unavailable(locale)
    }

    private func recognizer(for locale: Locale) -> SFSpeechRecognizer? {
        // For an unknown language the recogniser would quietly use the keyboard's.
        guard let supported = SpeechLocale.match(locale, in: SFSpeechRecognizer.supportedLocales()),
              let recognizer = SFSpeechRecognizer(locale: supported), recognizer.supportsOnDeviceRecognition else { return nil }
        return recognizer
    }

    func recognize(_ fileURL: URL, locale: Locale) async throws -> String {
        guard let recognizer = recognizer(for: locale) else { throw VoiceTranscriptionError.unavailable(locale) }
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        recognizer.queue = queue

        let request = SFSpeechURLRecognitionRequest(url: fileURL)
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        request.taskHint = .dictation

        let results = AsyncThrowingStream<RecognizedPart, any Error> { continuation in
            nonisolated(unsafe) let task = recognizer.recognitionTask(with: request) { @Sendable result, error in
                // Results with metadata end a part of the speech; the others are guesses on the way.
                if let result, result.isFinal || result.speechRecognitionMetadata != nil {
                    continuation.yield(RecognizedPart(result.bestTranscription))
                }
                if let error {
                    continuation.finish(throwing: error)
                } else if result?.isFinal == true {
                    continuation.finish()
                }
            }
            // Also called when the task awaiting the results is cancelled.
            continuation.onTermination = { _ in task.cancel() }
        }
        var parts: [RecognizedPart] = []
        do {
            for try await part in results { RecognizedPart.add(part, to: &parts) }
        } catch {
            switch Self.meaning(of: error as NSError) {
            // Silence at the end takes nothing away from what was said before.
            case .noSpeech: break
            case .switchedOff: throw VoiceTranscriptionError.unavailable(locale)
            case .other: throw error
            }
        }
        withExtendedLifetime(recognizer) {}
        return parts.map(\.text).joined(separator: " ")
    }

    enum ErrorMeaning { case noSpeech, switchedOff, other }

    /// Errors of the recognition service, which has no public codes for them.
    static func meaning(of error: NSError) -> ErrorMeaning {
        switch (error.domain, error.code) {
        case ("kAFAssistantErrorDomain", 1110): .noSpeech
        // Siri and dictation are turned off in Settings.
        case ("kLSRErrorDomain", 201): .switchedOff
        default: .other
        }
    }
}

/// A finished part of the speech. On the device the recogniser can start over after a
/// pause, so that its last result has only the last part.
struct RecognizedPart: Equatable {
    var text: String
    /// Seconds from the start of the recording.
    var start: TimeInterval

    init(text: String, start: TimeInterval) {
        self.text = text
        self.start = start
    }

    init(_ transcription: SFTranscription) {
        self.init(text: transcription.formattedString, start: transcription.segments.first?.timestamp ?? 0)
    }

    /// Adds a part, replacing those it covers: a result can also repeat all the speech so far.
    static func add(_ part: RecognizedPart, to parts: inout [RecognizedPart]) {
        guard !part.text.isEmpty else { return }
        parts.removeAll { $0.start >= part.start }
        parts.append(part)
    }
}

enum SpeechLocale {
    /// The supported locale for a language: the same region, or the language's main region,
    /// or any region. `nil` when the language isn't supported.
    static func match(_ locale: Locale, in supported: Set<Locale>) -> Locale? {
        let language = locale.language
        let candidates = supported
            .filter { $0.language.languageCode == language.languageCode && $0.language.script == language.script }
            .sorted { $0.identifier < $1.identifier }
        let main = language.languageCode.map { Locale.Language(identifier: $0.identifier).maximalIdentifier }
            .map { Locale.Language(identifier: $0).region }
        return candidates.first { $0.region == locale.region }
            ?? candidates.first { $0.region == main }
            ?? candidates.first
    }
}
#endif
