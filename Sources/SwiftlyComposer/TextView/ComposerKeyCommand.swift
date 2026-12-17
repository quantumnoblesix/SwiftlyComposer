#if canImport(UIKit)
import UIKit

/// A hardware-keyboard shortcut handled by the composer, e.g. Return to send.
public struct ComposerKeyCommand {
    public var input: String
    public var modifierFlags: UIKeyModifierFlags
    /// Shown in the iPad shortcut overlay when set.
    public var title: String?
    public var action: @MainActor () -> Void

    public init(input: String, modifierFlags: UIKeyModifierFlags = [], title: String? = nil, action: @escaping @MainActor () -> Void) {
        self.input = input
        self.modifierFlags = modifierFlags
        self.title = title
        self.action = action
    }

    /// Return without modifiers, typically to send the message. Shift-Return
    /// still starts a new paragraph.
    public static func enter(title: String? = nil, action: @escaping @MainActor () -> Void) -> ComposerKeyCommand {
        ComposerKeyCommand(input: "\r", title: title, action: action)
    }
}
#endif
