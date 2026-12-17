#if canImport(UIKit)
import SwiftUI

/// A row of ``ComposerSuggestionList``: a user, room, command or emoji.
public struct ComposerSuggestionItem: Identifiable {
    public var id: String
    public var title: String
    public var subtitle: String?
    /// An avatar or icon; initials on an accent circle when `nil`.
    public var image: Image?

    public init(id: String, title: String, subtitle: String? = nil, image: Image? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.image = image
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
                        .background(theme.colors.accent)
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
