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
        /// Replaces it with a custom emoji.
        case customEmoji(CustomEmoji)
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

    /// A custom emoji, inserted as its image in place of its typed shortcode.
    public static func customEmoji(_ emoji: CustomEmoji, image: Image? = nil) -> Self {
        Self(id: emoji.url, title: emoji.plainText, subtitle: emoji.title, image: image, completion: .customEmoji(emoji))
    }
}

/// A list of suggestions shown above the composer, at most four and a half rows tall
/// (two and a half at accessibility text sizes).
public struct ComposerSuggestionList: View {
    private let items: [ComposerSuggestionItem]
    private let theme: ComposerTheme
    private let highlightedID: String?
    private let onSelect: (ComposerSuggestionItem) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var scaledRowHeight: CGFloat = 52
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 32
    /// The height a row with a title and a subtitle needs in the theme's fonts.
    @State private var contentHeight: CGFloat = 0

    /// - Parameters:
    ///   - items: The rows.
    ///   - theme: The look of the list.
    ///   - highlightedID: The `id` of the row that Return would choose, drawn highlighted
    ///     and kept in view. `nil` highlights none.
    ///   - onSelect: Called with the row that is tapped.
    public init(
        items: [ComposerSuggestionItem],
        theme: ComposerTheme,
        highlightedID: String? = nil,
        onSelect: @escaping (ComposerSuggestionItem) -> Void
    ) {
        self.items = items
        self.theme = theme
        self.highlightedID = highlightedID
        self.onSelect = onSelect
    }

    /// Every row has the same height, at least the 44 points a button needs.
    private var rowHeight: CGFloat { max(scaledRowHeight, contentHeight, 44) }

    private var visibleRows: CGFloat {
        min(CGFloat(items.count), dynamicTypeSize.isAccessibilitySize ? 2.5 : 4.5)
    }

    public var body: some View {
        if !items.isEmpty {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            let isHighlighted = item.id == highlightedID
                            Button { onSelect(item) } label: {
                                row(item)
                                    .frame(height: rowHeight)
                                    .background { if isHighlighted { highlight } }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isHighlighted ? .isSelected : [])
                            .id(item.id)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: highlightedID, initial: true) {
                    if let highlightedID { proxy.scrollTo(highlightedID) }
                }
            }
            .frame(height: rowHeight * visibleRows)
            .background(alignment: .top) { measuredRow }
            .composerSurface(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var highlight: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(theme.accentStyle(opacity: 0.16))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
    }

    /// An invisible row that tells how tall the theme's fonts are at the current text size.
    private var measuredRow: some View {
        row(ComposerSuggestionItem(id: "", title: "Ag", subtitle: "Ag"))
            .padding(.vertical, 6)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            .hidden()
            .accessibilityHidden(true)
    }

    private func row(_ item: ComposerSuggestionItem) -> some View {
        HStack(spacing: 10) {
            Group {
                if let image = item.image {
                    image.resizable().scaledToFill()
                } else {
                    Text(item.title.trimmingCharacters(in: CharacterSet(charactersIn: "@#:/")).prefix(1).uppercased())
                        .font(.system(size: avatarSize * 15 / 32, weight: .semibold))
                        .foregroundStyle(theme.colors.onAccent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.accentStyle)
                }
            }
            .frame(width: avatarSize, height: avatarSize)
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
    }
}
#endif
