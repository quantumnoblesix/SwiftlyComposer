#if canImport(UIKit)
import AVFoundation
import UIKit

/// Calls back when recording has to pause: something else takes the audio
/// (a phone call, Siri) or the app enters the background. Observes for as long
/// as it lives.
final class VoiceInterruptionObserver: NSObject, Sendable {
    private let onInterruption: @MainActor @Sendable () async -> Void

    init(onInterruption: @escaping @MainActor @Sendable () async -> Void) {
        self.onInterruption = onInterruption
        super.init()
        // Observers added with a selector are removed when they are deallocated.
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(audioInterrupted), name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(enteredBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        // What an app extension gets instead.
        center.addObserver(self, selector: #selector(enteredBackground), name: .NSExtensionHostDidEnterBackground, object: nil)
    }

    @objc private func audioInterrupted(_ notification: Notification) {
        let type = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
        // The end is ignored: recording only continues when the user says so.
        guard type == .began else { return }
        interrupt()
    }

    @objc private func enteredBackground(_ notification: Notification) {
        interrupt()
    }

    private func interrupt() {
        Task { @MainActor [onInterruption] in await onInterruption() }
    }
}

/// Runs `operation`, asking the system not to suspend the process until it is
/// done. Unlike a background task of `UIApplication`, this works in app extensions.
@MainActor
func withBackgroundTime<Value>(_ reason: String, _ operation: () async throws -> Value) async rethrows -> Value {
    let done = DispatchSemaphore(value: 0)
    ProcessInfo.processInfo.performExpiringActivity(withReason: reason) { isExpired in
        if isExpired {
            // Out of time: let go, or the system ends the process.
            done.signal()
        } else {
            done.wait()
        }
    }
    defer { done.signal() }
    return try await operation()
}
#endif
