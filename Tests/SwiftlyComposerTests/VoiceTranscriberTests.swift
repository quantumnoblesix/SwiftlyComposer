#if canImport(UIKit)
import Foundation
import Synchronization
import Testing
@testable import SwiftlyComposer

/// Recognises whatever the test says, and notes what it was asked.
private final class FakeSpeechBackend: SpeechBackend {
    let needsPermission: Bool
    let availability: OnDeviceVoiceTranscriber.Availability
    let result: @Sendable () async throws -> String
    let calls = Mutex<[String]>([])

    init(
        needsPermission: Bool = true,
        availability: OnDeviceVoiceTranscriber.Availability = .available,
        result: @escaping @Sendable () async throws -> String = { "Hello" }
    ) {
        self.needsPermission = needsPermission
        self.availability = availability
        self.result = result
    }

    func availability(for locale: Locale) async -> OnDeviceVoiceTranscriber.Availability { availability }

    func installModel(for locale: Locale) async throws {
        calls.withLock { $0.append("install") }
        _ = try await result()
    }

    func recognize(_ fileURL: URL, locale: Locale) async throws -> String {
        calls.withLock { $0.append("recognize \(fileURL.lastPathComponent) \(locale.identifier)") }
        return try await result()
    }
}

@Suite struct VoiceTranscriberTests {
    private let file = URL(fileURLWithPath: "/voice.m4a")
    private let locale = Locale(identifier: "it_IT")

    private func transcriber(_ backend: FakeSpeechBackend, hasDescription: Bool = true, isAllowed: Bool = true) -> OnDeviceVoiceTranscriber {
        OnDeviceVoiceTranscriber(backend: backend, permission: SpeechPermission(hasUsageDescription: { hasDescription }, request: {
            // The system would stop the app here.
            #expect(hasDescription)
            backend.calls.withLock { $0.append("ask") }
            return isAllowed
        }))
    }

    @Test func returnsTheTextOfTheFile() async throws {
        let backend = FakeSpeechBackend { " Ciao a tutti \n" }
        #expect(try await transcriber(backend).transcribe(file, locale: locale) == "Ciao a tutti")
        #expect(backend.calls.withLock { $0 } == ["ask", "recognize voice.m4a it_IT"])
    }

    @Test func permissionIsOnlyAskedWhereNeeded() async throws {
        let backend = FakeSpeechBackend(needsPermission: false)
        #expect(try await transcriber(backend, hasDescription: false, isAllowed: false).transcribe(file, locale: locale) == "Hello")
        #expect(backend.calls.withLock { $0 }.count == 1)
    }

    @Test func missingUsageDescriptionIsReportedBeforeAsking() async {
        let backend = FakeSpeechBackend()
        let transcriber = transcriber(backend, hasDescription: false)
        await #expect(throws: VoiceTranscriptionError.missingUsageDescription) { try await transcriber.transcribe(file, locale: locale) }
        #expect(await transcriber.availability(for: locale) == .unavailable)
        #expect(backend.calls.withLock { $0 }.isEmpty)
    }

    @Test func deniedPermission() async {
        let backend = FakeSpeechBackend()
        await #expect(throws: VoiceTranscriptionError.permissionDenied) {
            try await transcriber(backend, isAllowed: false).transcribe(file, locale: locale)
        }
        #expect(backend.calls.withLock { $0 } == ["ask"])
    }

    @Test func languagesTheDeviceCannotRecogniseAreReportedWithoutAsking() async {
        for (availability, error) in [(.unavailable, .unavailable(locale)), (.needsModel, .modelNotInstalled(locale))] as [(OnDeviceVoiceTranscriber.Availability, VoiceTranscriptionError)] {
            let backend = FakeSpeechBackend(availability: availability)
            await #expect(throws: error) { try await transcriber(backend).transcribe(file, locale: locale) }
            #expect(await transcriber(backend).availability(for: locale) == availability)
            #expect(backend.calls.withLock { $0 }.isEmpty)
        }
    }

    @Test func modelsAreOnlyInstalledWhenMissing() async throws {
        let missing = FakeSpeechBackend(availability: .needsModel)
        try await transcriber(missing).installModel(for: locale)
        #expect(missing.calls.withLock { $0 } == ["install"])

        let present = FakeSpeechBackend()
        try await transcriber(present).installModel(for: locale)
        #expect(present.calls.withLock { $0 }.isEmpty)

        let unsupported = FakeSpeechBackend(availability: .unavailable)
        await #expect(throws: VoiceTranscriptionError.unavailable(locale)) { try await transcriber(unsupported).installModel(for: locale) }
    }

    @Test func silenceAndOtherErrors() async {
        await #expect(throws: VoiceTranscriptionError.noSpeech) {
            try await transcriber(FakeSpeechBackend { " \n" }).transcribe(file, locale: locale)
        }
        let error = NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "Broken file"])
        await #expect(throws: VoiceTranscriptionError.failed("Broken file")) {
            try await transcriber(FakeSpeechBackend { throw error }).transcribe(file, locale: locale)
        }
    }

    @Test func cancellingThrowsACancellationError() async {
        // Whatever the system reports then, and even if it finishes anyway.
        let results: [@Sendable () async throws -> String] = [
            { try await Task.sleep(for: .seconds(60)); return "late" },
            { try? await Task.sleep(for: .seconds(60)); throw NSError(domain: "kAFAssistantErrorDomain", code: 216) },
            { try? await Task.sleep(for: .seconds(60)); return "late" },
        ]
        for result in results {
            let backend = FakeSpeechBackend(result: result)
            let transcriber = transcriber(backend)
            let task = Task { [file, locale] in try await transcriber.transcribe(file, locale: locale) }
            while backend.calls.withLock({ $0.count }) < 2 { await Task.yield() }
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
        }
    }

    // MARK: SFSpeechRecognizer

    @Test func partsAfterAPauseAreJoined() {
        var parts: [RecognizedPart] = []
        RecognizedPart.add(RecognizedPart(text: "Hello.", start: 0.3), to: &parts)
        RecognizedPart.add(RecognizedPart(text: "See you at nine.", start: 4), to: &parts)
        // The last part again, corrected.
        RecognizedPart.add(RecognizedPart(text: "See you at 9.", start: 4), to: &parts)
        RecognizedPart.add(RecognizedPart(text: "", start: 0), to: &parts)
        #expect(parts.map(\.text) == ["Hello.", "See you at 9."])
        // A result with all the speech replaces the parts.
        RecognizedPart.add(RecognizedPart(text: "Hello. See you at 9.", start: 0.3), to: &parts)
        #expect(parts.map(\.text) == ["Hello. See you at 9."])
    }

    @Test func serviceErrorsHaveMeanings() {
        #expect(RecognizerSpeechBackend.meaning(of: NSError(domain: "kAFAssistantErrorDomain", code: 1110)) == .noSpeech)
        #expect(RecognizerSpeechBackend.meaning(of: NSError(domain: "kLSRErrorDomain", code: 201)) == .switchedOff)
        #expect(RecognizerSpeechBackend.meaning(of: NSError(domain: "kLSRErrorDomain", code: 300)) == .other)
    }

    @Test(arguments: [
        ("en_GB", "en-GB"), ("en_IT", "en-US"), ("en", "en-US"), ("de_CH", "de-DE"), ("pt", "pt-BR"),
        ("zh_TW", "zh-TW"), ("zh_CN", "zh-CN"), ("tlh", nil),
    ] as [(String, String?)])
    func localesAreMatchedByLanguage(locale: String, expected: String?) {
        let supported = Set(["en-US", "en-GB", "en-AU", "de-DE", "pt-PT", "pt-BR", "zh-CN", "zh-TW"].map(Locale.init(identifier:)))
        #expect(SpeechLocale.match(Locale(identifier: locale), in: supported)?.identifier(.bcp47) == expected)
    }

    // MARK: Strings

    @Test func messages() {
        var strings = VoiceTranscriptionStrings()
        strings.noSpeech = "Nessuna voce"
        #expect(strings.message(for: VoiceTranscriptionError.noSpeech) == "Nessuna voce")
        #expect(strings.message(for: VoiceTranscriptionError.failed("internal detail")) == strings.failed)
        #expect(strings.message(for: URLError(.badURL)) == strings.failed)
        #expect(strings.message(for: CancellationError()) == nil)
    }
}
#endif
