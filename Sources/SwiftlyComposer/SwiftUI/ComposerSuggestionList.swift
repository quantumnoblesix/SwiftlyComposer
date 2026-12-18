#if canImport(UIKit)
import SwiftUI

/// A row of ``ComposerSuggestionList``: a user, room, command or emoji, and
/// what choosing it puts in the composer.
public struct ComposerSuggestionItem: Identifiable {
    /// What choosing a suggestion does to the typed `@ali`, `#ra`, `/sh` or `:smi`.
    public enum Completion {
        /// Replaces it with a mention pill.
        case mention(Mention)
        /// Replaces it with an `@room` mention.
        case atRoom
        /// Replaces it with text, e.g. an emoji.
        case text(String)
        /// Turns the message into the slash command `name`.
        case command(String)
        /// Runs your code.
        case custom(@MainActor (ComposerViewModel, SuggestionPattern) -> Void)
    }

    public var id: String
    public var title: String
    public var subtitle: String?
    /// An avatar or icon; initials on an accent circle when `nil`.
    public var image: Image?
    /// What choosing the row does, when the bar completes it (see ``ComposerBar/suggestionProvider(_:)``).
    public var completion: Completion?

    public init(id: String, title: String, subtitle: String? = nil, image: Image? = nil, completion: Completion? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.image = image
        self.completion = completion
    }

    /// A user, mentioned with a `matrix.to` permalink.
    public static func user(id: String, displayName: String, avatar: Image? = nil) -> Self {
        Self(id: id, title: displayName, subtitle: id, image: avatar,
             completion: .mention(Mention(kind: .user, url: "https://matrix.to/#/\(id)", displayText: displayName)))
    }

    /// A room, mentioned with a `matrix.to` permalink of its alias or ID.
    public static func room(id: String, name: String, avatar: Image? = nil) -> Self {
        Self(id: id, title: name, subtitle: id, image: avatar,
             completion: .mention(Mention(kind: .room, url: "https://matrix.to/#/\(id)", displayText: id)))
    }

    /// `@room`, notifying everyone in the room.
    public static func atRoom(title: String = "Everyone", image: Image? = Image(systemName: "person.3.fill")) -> Self {
        Self(id: "@room", title: title, subtitle: "@room", image: image, completion: .atRoom)
    }

    /// A slash command.
    public static func command(_ name: String, description: String? = nil, image: Image? = Image(systemName: "command")) -> Self {
        Self(id: "/" + name, title: "/" + name, subtitle: description, image: image, completion: .command(name))
    }

    /// An emoji, inserted in place of its typed shortcode.
    public static func emoji(_ emoji: String, shortcode: String) -> Self {
        Self(id: ":" + shortcode, title: "\(emoji) :\(shortcode):", completion: .text(emoji))
    }
}

/// A list of suggestions shown above the composer, at most four and a half rows tall.
public struct ComposerSuggestionList: View {
    private let items: [ComposerSuggestionItem]
    private let theme: ComposerTheme
    private let onSelect: (ComposerSuggestionItem) -> Void

    private let rowHeight: CGFloat = 52

    public init(items: [ComposerSuggestionItem], theme: ComposerTheme, onSelect: @escaping (ComposerSuggestionItem) -> Void) {
        self.items = items
        self.theme = theme
        self.onSelect = onSelect
    }

    public var body: some View {
        if !items.isEmpty {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        Button { onSelect(item) } label: { row(item) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: rowHeight * min(CGFloat(items.count), 4.5))
            .composerSurface(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func row(_ item: ComposerSuggestionItem) -> some View {
        HStack(spacing: 10) {
            Group {
                if let image = item.image {
                    image.resizable().scaledToFill()
                } else {
                    Text(item.title.trimmingCharacters(in: CharacterSet(charactersIn: "@#:/")).prefix(1).uppercased())
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.colors.onAccent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.accentStyle)
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(theme.fonts.suggestionTitle)
                    .lineLimit(1)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(theme.fonts.suggestionSubtitle)
                        .foregroundStyle(theme.colors.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: rowHeight)
        .contentShape(Rectangle())
    }
}
#endif
