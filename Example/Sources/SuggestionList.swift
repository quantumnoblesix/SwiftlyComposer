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

struct SuggestionList: View {
    let composer: ComposerViewModel
    let suggestion: SuggestionPattern

    private struct Item: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let select: @MainActor () -> Void
    }

    var body: some View {
        let items = self.items
        if !items.isEmpty {
            List(items) { item in
                Button(action: item.select) {
                    VStack(alignment: .leading) {
                        Text(item.title)
                        Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.plain)
            .frame(maxHeight: 180)
        }
    }

    private var items: [Item] {
        let query = suggestion.text.lowercased()
        func matches(_ text: String) -> Bool { query.isEmpty || text.lowercased().contains(query) }

        switch suggestion.key {
        case .at:
            var items = SampleData.users.filter { matches($0.name) }.map { user in
                Item(id: user.id, title: user.name, subtitle: user.id) {
                    composer.insertMention(
                        Mention(kind: .user, url: "https://matrix.to/#/\(user.id)", displayText: user.name),
                        replacing: suggestion
                    )
                }
            }
            if matches("room") {
                items.append(Item(id: "@room", title: "@room", subtitle: "Notify everyone") {
                    composer.insertAtRoomMention(replacing: suggestion)
                })
            }
            return items
        case .hash:
            return SampleData.rooms.filter { matches($0.name) || matches($0.alias) }.map { room in
                Item(id: room.alias, title: room.name, subtitle: room.alias) {
                    composer.insertMention(
                        Mention(kind: .room, url: "https://matrix.to/#/\(room.alias)", displayText: room.alias),
                        replacing: suggestion
                    )
                }
            }
        case .slash:
            return SampleData.commands.filter(matches).map { command in
                Item(id: command, title: "/\(command)", subtitle: "Command") {
                    composer.setCommand(command)
                }
            }
        case .colon:
            return SampleData.emoji.filter { matches($0.name) }.map { emoji in
                Item(id: emoji.name, title: "\(emoji.value) :\(emoji.name):", subtitle: "Emoji") {
                    composer.replaceText(of: suggestion, with: emoji.value)
                }
            }
        case .custom:
            return []
        }
    }
}
