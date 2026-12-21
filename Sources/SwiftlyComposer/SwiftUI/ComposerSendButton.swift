#if canImport(UIKit)
import SwiftUI

/// The round send button of ``ComposerBar``, in the theme's accent colour.
/// Replace it with ``ComposerBar/sendButton(_:)``.
public struct ComposerSendButton: View {
    /// What a send button needs to know.
    public struct Configuration {
        /// Whether there is something to send.
        public let isEnabled: Bool
        /// Whether the message being sent is an edit (the button confirms).
        public let isEditing: Bool
        /// Sends the message.
        public let send: @MainActor () -> Void
    }

    private let configuration: Configuration
    private let theme: ComposerTheme

    public init(configuration: Configuration, theme: ComposerTheme) {
        self.configuration = configuration
        self.theme = theme
    }

    public var body: some View {
        let size = theme.metrics.buttonSize
        // Inside the shared surface the circle is a little smaller, like WhatsApp's, so it
        // stays within a line of text when long text flows around it.
        let circle = theme.isUnified ? size - 8 : size
        Button(action: configuration.send) {
            (configuration.isEditing ? theme.icons.confirmEdit : theme.icons.send)
                .font(.system(size: circle * 0.45, weight: .bold))
                .foregroundStyle(theme.colors.onAccent)
                .symbolEffect(.bounce, value: configuration.isEnabled)
                .frame(width: circle, height: circle)
                .composerProminentSurface(
                    // Glass on glass looks muddy: inside the shared surface the button is a flat fill.
                    theme.isUnified ? .solid(.clear) : theme.surface,
                    tint: configuration.isEnabled ? theme.colors.accent : theme.colors.disabled,
                    in: Circle()
                )
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!configuration.isEnabled)
        .animation(.easeOut(duration: 0.15), value: configuration.isEnabled)
        .accessibilityLabel(configuration.isEditing ? theme.strings.confirmEdit : theme.strings.send)
        .keyboardShortcut(.return, modifiers: .command)
    }
}
#endif
