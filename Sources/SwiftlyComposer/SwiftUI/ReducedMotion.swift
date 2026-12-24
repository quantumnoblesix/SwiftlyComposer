#if canImport(UIKit)
import SwiftUI

/// What the bar's animations become with the Reduce Motion setting: views fade in
/// place instead of springing, sliding or growing.
extension Animation {
    func reduced(_ reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : self
    }
}

extension AnyTransition {
    /// Grows in from `scale` while fading.
    static func composerPop(_ scale: CGFloat, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: scale).combined(with: .opacity)
    }

    /// Slides up from the bottom edge while fading.
    static func composerRise(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }
}
#endif
