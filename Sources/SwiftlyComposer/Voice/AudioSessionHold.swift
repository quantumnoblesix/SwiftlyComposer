#if canImport(UIKit)
import AVFoundation

/// The shared audio session while the recorder or the player uses it. Released
/// only by the one that activated it, so other apps' audio continues.
@MainActor
final class AudioSessionHold {
    private(set) var isActive = false
    /// Replaced in tests.
    var setActive: @MainActor (Bool) throws -> Void = { isActive in
        try AVAudioSession.sharedInstance().setActive(isActive, options: isActive ? [] : .notifyOthersOnDeactivation)
    }

    func activate() throws {
        try setActive(true)
        isActive = true
    }

    /// Does nothing unless ``activate()`` succeeded before.
    func release() {
        guard isActive else { return }
        isActive = false
        try? setActive(false)
    }
}
#endif
