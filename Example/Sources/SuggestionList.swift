import SwiftUI
import SwiftlyComposer

/// Sample users, rooms, commands and emoji for the suggestion list.
enum SampleData {
    static let users: [(name: String, id: String)] = [
        ("Alice", "@alice:example.org"),
        ("Bob", "@bob:example.org"),
        ("Carol", "@carol:example.org"),
    ]
    static let rooms: [(name: String, alias: String)] = [
        ("General", "#general:example.org"),
        ("Random", "#random:example.org"),
    ]
    static let commands = ["shrug", "me", "spoiler", "topic"]
    static let emoji: [(name: String, value: String)] = [
        ("smile", "😄"), ("heart", "❤️"), ("thumbsup", "👍"), ("tada", "🎉"),
    ]
    /// A custom emoji, whose image would come from your server.
    static let swift = CustomEmoji(shortcode: "swift", url: "mxc://example.org/swift", title: "Swift bird")

    static func image(for emoji: CustomEmoji) -> UIImage? {
        guard emoji.url == swift.url else { return nil }
        return UIImage(systemName: "swift")?.withTintColor(.systemOrange, renderingMode: .alwaysOriginal)
    }
}

extension SampleData {
    /// Suggestion rows for what is being typed; the bar completes the chosen one.
    static func suggestions(for suggestion: SuggestionPattern) async -> [ComposerSuggestionItem] {
        let query = suggestion.text.lowercased()
        func matches(_ text: String) -> Bool { query.isEmpty || text.lowercased().contains(query) }
        switch suggestion.key {
        case .at:
            var items = users.filter { matches($0.name) }.map { ComposerSuggestionItem.user(id: $0.id, displayName: $0.name) }
            if matches("room") || matches("everyone") {
                items.insert(.atRoom(), at: 0)
            }
            return items
        case .hash:
            return rooms.filter { matches($0.name) || matches($0.alias) }.map { ComposerSuggestionItem.room(id: $0.alias, name: $0.name) }
        case .slash:
            return commands.filter(matches).map { ComposerSuggestionItem.command($0, description: "Command") }
        case .colon:
            let custom = matches(swift.shortcode) ? [ComposerSuggestionItem.customEmoji(swift, image: Image(systemName: "swift"))] : []
            return custom + emoji.filter { matches($0.name) }.map { ComposerSuggestionItem.emoji($0.value, shortcode: $0.name) }
        case .custom:
            return []
        }
    }
}
