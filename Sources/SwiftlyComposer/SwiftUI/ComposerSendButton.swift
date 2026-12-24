#if canImport(UIKit)
import SwiftUI

/// The round send button of ``ComposerBar``, in the theme's accent colour. Holding it
/// shows the send options, if there are any.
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
        /// Other ways to send, to offer when the button is held; empty while editing.
        /// ``ComposerSendMenu`` shows them for you.
        public let options: [ComposerSendOption]
        /// Sends the message as a send option asks, e.g. silently or later;
        /// `nil` when the composer only sends at once.
        public let deliver: (@MainActor (ComposerDelivery) -> Void)?

        init(
            isEnabled: Bool,
            isEditing: Bool,
            send: @escaping @MainActor () -> Void,
            options: [ComposerSendOption] = [],
            deliver: (@MainActor (ComposerDelivery) -> Void)? = nil
        ) {
            self.isEnabled = isEnabled
            self.isEditing = isEditing
            self.send = send
            self.deliver = deliver
            // An edit is saved at once. The built-in options do nothing without `deliver`.
            self.options = isEditing ? [] : options.filter { $0.isCustom || deliver != nil }
        }
    }

    private let configuration: Configuration
    private let theme: ComposerTheme
    private let strings: ComposerSendOptionStrings

    public init(configuration: Configuration, theme: ComposerTheme, strings: ComposerSendOptionStrings = ComposerSendOptionStrings()) {
        self.configuration = configuration
        self.theme = theme
        self.strings = strings
    }

    public var body: some View {
        let size = theme.metrics.buttonSize
        // Inside the shared surface the circle is a little smaller, like WhatsApp's, so it
        // stays within a line of text when long text flows around it.
        let circle = theme.isUnified ? size - 8 : size
        ComposerSendMenu(configuration: configuration, strings: strings) {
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
                // Set around the menu, it would also reveal the hidden button for ⌘Return.
                .accessibilityLabel(configuration.isEditing ? theme.strings.confirmEdit : theme.strings.send)
        }
        .animation(.easeOut(duration: 0.15), value: configuration.isEnabled)
    }
}
#endif
