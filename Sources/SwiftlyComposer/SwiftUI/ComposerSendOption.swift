#if canImport(UIKit)
import SwiftUI

/// How a message is to be delivered, as chosen from the send button's menu.
public struct ComposerDelivery: Hashable, Codable, Sendable {
    /// Whether the message arrives without a sound or vibration.
    public var isSilent: Bool
    /// When to send the message, or `nil` for now.
    public var date: Date?

    public init(isSilent: Bool = false, date: Date? = nil) {
        self.isSilent = isSilent
        self.date = date
    }

    /// Now, with a notification: what a tap on the send button does.
    public static let standard = ComposerDelivery()
}

/// An item of the menu shown by holding the send button: one of the built-in ways to
/// send, or your own.
///
/// ```swift
/// [
///     .silent,
///     .schedule.title("Send Later"),
///     .custom(id: "effect", title: "Send with Effect", image: Image(systemName: "sparkles")) { chooseEffect() },
/// ]
/// ```
public struct ComposerSendOption: Identifiable {
    public enum Kind {
        /// Sends without a sound or vibration for the people who receive it.
        case silent
        /// Asks for a date and time in the future.
        case schedule
        /// Runs your code, which sends the message if it should be sent.
        case custom(@MainActor () -> Void)
    }

    public let id: String
    public var kind: Kind
    /// The title, or the string from ``ComposerSendOptionStrings`` for built-in options when `nil`.
    public var title: String?
    /// The icon, or a system icon for built-in options when `nil`.
    public var image: Image?
    public var role: ButtonRole?

    public init(id: String, kind: Kind, title: String? = nil, image: Image? = nil, role: ButtonRole? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.image = image
        self.role = role
    }

    public static var silent: Self { Self(id: "silent", kind: .silent) }
    public static var schedule: Self { Self(id: "schedule", kind: .schedule) }

    /// An option of your own.
    public static func custom(id: String, title: String, image: Image? = nil, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) -> Self {
        Self(id: id, kind: .custom(action), title: title, image: image, role: role)
    }

    /// The same option with another title.
    public func title(_ title: String) -> Self {
        var option = self
        option.title = title
        return option
    }

    /// The same option with another icon.
    public func image(_ image: Image) -> Self {
        var option = self
        option.image = image
        return option
    }

    var isCustom: Bool {
        if case .custom = kind { true } else { false }
    }

    func resolvedTitle(_ strings: ComposerSendOptionStrings) -> String {
        if let title { return title }
        switch kind {
        case .silent: return strings.sendSilently
        case .schedule: return strings.schedule
        case .custom: return id
        }
    }

    var resolvedImage: Image? {
        if let image { return image }
        switch kind {
        case .silent: return Image(systemName: "bell.slash")
        case .schedule: return Image(systemName: "calendar.badge.clock")
        case .custom: return nil
        }
    }
}

/// The strings of the send options and the scheduling sheet, in English by default.
public struct ComposerSendOptionStrings: Hashable, Sendable {
    public var sendSilently = "Send silently"
    public var schedule = "Schedule message"
    /// The scheduling sheet's title.
    public var scheduleTitle = "Schedule message"
    /// The label of the sheet's date picker.
    public var date = "Date and time"
    /// The button that confirms the chosen date.
    public var confirmSchedule = "Schedule"
    public var cancel = "Cancel"
    public var inOneHour = "In 1 hour"
    public var thisEvening = "This evening"
    public var tomorrowMorning = "Tomorrow morning"
    public var nextMonday = "Next Monday"

    public init() {}

    /// The title of a suggested time.
    public func title(for preset: ComposerSchedulePreset) -> String {
        switch preset {
        case .inOneHour: inOneHour
        case .thisEvening: thisEvening
        case .tomorrowMorning: tomorrowMorning
        case .nextMonday: nextMonday
        }
    }
}

/// A button that sends on a tap and shows the send options when held; without options it
/// is a plain button. ``ComposerSendButton`` is one, and a send button of your own can be too:
///
/// ```swift
/// .sendButton { configuration in
///     ComposerSendMenu(configuration: configuration) {
///         Image(systemName: "paperplane.fill")
///             .accessibilityLabel("Send")
///     }
/// }
/// ```
///
/// VoiceOver offers the options as actions of the button, and ⌘Return sends.
///
/// Give `label` its accessibility label, rather than the menu around it.
public struct ComposerSendMenu<Label: View>: View {
    private let configuration: ComposerSendButton.Configuration
    private let strings: ComposerSendOptionStrings
    private let label: Label
    @State private var isScheduling = false

    public init(
        configuration: ComposerSendButton.Configuration,
        strings: ComposerSendOptionStrings = ComposerSendOptionStrings(),
        @ViewBuilder label: () -> Label
    ) {
        self.configuration = configuration
        self.strings = strings
        self.label = label()
    }

    public var body: some View {
        Group {
            if configuration.options.isEmpty {
                Button(action: configuration.send) { label }
                    .keyboardShortcut(.return, modifiers: .command)
            } else {
                Menu {
                    optionButtons(showsImages: true)
                } label: {
                    label
                } primaryAction: {
                    configuration.send()
                }
                .menuStyle(.button)
                .accessibilityActions { optionButtons(showsImages: false) }
                // On a button of its own, so the shortcut can't open the menu or pick an option.
                .background {
                    Button("", action: configuration.send)
                        .keyboardShortcut(.return, modifiers: .command)
                        .opacity(0)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(!configuration.isEnabled)
        .sheet(isPresented: $isScheduling) {
            ComposerScheduleSheet(strings: strings) { date in
                configuration.deliver?(ComposerDelivery(date: date))
            }
        }
    }

    private func optionButtons(showsImages: Bool) -> some View {
        ForEach(configuration.options) { option in
            Button(role: option.role) {
                choose(option)
            } label: {
                Text(option.resolvedTitle(strings))
                if showsImages { option.resolvedImage }
            }
        }
    }

    private func choose(_ option: ComposerSendOption) {
        switch option.kind {
        case .silent: configuration.deliver?(ComposerDelivery(isSilent: true))
        case .schedule: isScheduling = true
        case .custom(let action): action()
        }
    }
}
#endif
