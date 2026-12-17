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
}

extension SampleData {
    /// Suggestion rows for what is being typed.
    static func items(for suggestion: SuggestionPattern) -> [ComposerSuggestionItem] {
        let query = suggestion.text.lowercased()
        func matches(_ text: String) -> Bool { query.isEmpty || text.lowercased().contains(query) }
        switch suggestion.key {
        case .at:
            var items = users.filter { matches($0.name) }.map {
                ComposerSuggestionItem(id: $0.id, title: $0.name, subtitle: $0.id)
            }
            if matches("room") || matches("everyone") {
                items.insert(ComposerSuggestionItem(id: "@room", title: "Everyone", subtitle: "@room", image: Image(systemName: "person.3.fill")), at: 0)
            }
            return items
        case .hash:
            return rooms.filter { matches($0.name) || matches($0.alias) }.map {
                ComposerSuggestionItem(id: $0.alias, title: $0.name, subtitle: $0.alias)
            }
        case .slash:
            return commands.filter(matches).map {
                ComposerSuggestionItem(id: $0, title: "/\($0)", subtitle: "Command", image: Image(systemName: "command"))
            }
        case .colon:
            return emoji.filter { matches($0.name) }.map {
                ComposerSuggestionItem(id: $0.name, title: "\($0.value) :\($0.name):")
            }
        case .custom:
            return []
        }
    }

    /// Completes a suggestion with the chosen row.
    @MainActor
    static func select(_ item: ComposerSuggestionItem, for suggestion: SuggestionPattern, in composer: ComposerViewModel) {
        switch suggestion.key {
        case .at where item.id == "@room":
            composer.insertAtRoomMention(replacing: suggestion)
        case .at:
            composer.insertMention(Mention(kind: .user, url: "https://matrix.to/#/\(item.id)", displayText: item.title), replacing: suggestion)
        case .hash:
            composer.insertMention(Mention(kind: .room, url: "https://matrix.to/#/\(item.id)", displayText: item.id), replacing: suggestion)
        case .slash:
            composer.setCommand(item.id)
        case .colon:
            if let emoji = emoji.first(where: { $0.name == item.id }) {
                composer.replaceText(of: suggestion, with: emoji.value)
            }
        case .custom:
            break
        }
    }
}
