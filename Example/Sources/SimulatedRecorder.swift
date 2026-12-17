import AVFoundation
import SwiftlyComposer

/// A recorder that needs no microphone: it invents speech-like levels and
/// writes a soft tone following them, so the voice UI can be tried anywhere.
@MainActor
final class SimulatedRecorder: VoiceMessageRecorder {
    private var start = Date()
    private var levels: [Float] = []
    private var isRecording = false

    func start() async throws {
        start = Date()
        levels = []
        isRecording = true
    }

    func sampleLevel() -> Float {
        let t = Float(Date().timeIntervalSince(start))
        let syllables = abs(sin(t * 7)) * 0.6 + abs(sin(t * 2.3)) * 0.3
        let level = min(1, syllables + Float.random(in: 0...0.15))
        levels.append(level)
        return level
    }

    var currentTime: TimeInterval { isRecording ? Date().timeIntervalSince(start) : 0 }

    func stop() async throws -> VoiceMessage {
        let duration = currentTime
        isRecording = false
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("simulated-\(UUID().uuidString).caf")
        try writeTone(to: url, duration: duration)
        let waveform = (0..<100).map { index -> Float in
            guard !levels.isEmpty else { return 0 }
            return levels[min(levels.count - 1, index * levels.count / 100)]
        }
        return VoiceMessage(fileURL: url, duration: duration, waveform: waveform, contentType: "audio/x-caf")
    }

    func cancel() {
        isRecording = false
    }

    private func writeTone(to url: URL, duration: TimeInterval) throws {
        let sampleRate = 22_050.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        let frames = AVAudioFrameCount(max(1, duration * sampleRate))
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for frame in 0..<Int(frames) {
            let progress = Double(frame) / Double(frames)
            let level = levels.isEmpty ? 0.3 : Double(levels[min(levels.count - 1, Int(progress * Double(levels.count)))])
            samples[frame] = Float(sin(2 * .pi * 330 * Double(frame) / sampleRate) * 0.2 * level)
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
    }
}
