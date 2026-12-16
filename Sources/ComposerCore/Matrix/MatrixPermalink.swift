/// A Matrix permalink: a `https://matrix.to/#/…` link or a `matrix:` URI.
public struct MatrixPermalink: Hashable, Sendable {
    public enum Entity: Hashable, Sendable {
        /// A user ID such as `@alice:example.org`.
        case user(String)
        /// A room alias such as `#room:example.org`.
        case roomAlias(String)
        /// A room ID such as `!abc:example.org`.
        case roomID(String)
    }

    public let entity: Entity
    /// The event the link points at, if it is an event permalink.
    public let eventID: String?

    /// Parses a permalink. Returns `nil` for anything else.
    public init?(_ string: String) {
        let trimmed = string.trimmingWhitespace()
        let lowercased = trimmed.lowercased()

        var identifier: String
        var eventID: String?

        if let prefix = ["https://matrix.to/#/", "http://matrix.to/#/"].first(where: lowercased.hasPrefix) {
            let path = trimmed.dropFirst(prefix.count).prefix { $0 != "?" }
            let components = path.split(separator: "/", omittingEmptySubsequences: false)
            guard let first = components.first else { return nil }
            identifier = String(first).removingPercentEncoding()
            if components.count > 1 {
                eventID = String(components[1]).removingPercentEncoding()
            }
        } else if lowercased.hasPrefix("matrix:") {
            let path = trimmed.dropFirst("matrix:".count).prefix { $0 != "?" && $0 != "#" }
            let components = path.split(separator: "/", omittingEmptySubsequences: false).map {
                String($0).removingPercentEncoding()
            }
            guard components.count >= 2 else { return nil }
            switch components[0] {
            case "u": identifier = "@" + components[1]
            case "r": identifier = "#" + components[1]
            case "roomid": identifier = "!" + components[1]
            default: return nil
            }
            if components.count >= 4, components[2] == "e" {
                eventID = "$" + components[3]
            }
        } else {
            return nil
        }

        guard identifier.count > 1, let sigil = identifier.first else { return nil }
        switch sigil {
        case "@": entity = .user(identifier)
        case "#": entity = .roomAlias(identifier)
        case "!": entity = .roomID(identifier)
        default: return nil
        }
        self.eventID = eventID.flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// Decides which links are mentions.
public protocol MentionDetector: Sendable {
    /// The kind of mention a link target is, or `nil` if it is an ordinary link.
    func mentionKind(forURL url: String) -> Mention.Kind?
}

/// Detects Matrix user and room permalinks. Event permalinks are ordinary links.
public struct MatrixMentionDetector: MentionDetector {
    public init() {}

    public func mentionKind(forURL url: String) -> Mention.Kind? {
        guard let permalink = MatrixPermalink(url), permalink.eventID == nil else { return nil }
        switch permalink.entity {
        case .user: return .user
        case .roomAlias, .roomID: return .room
        }
    }
}

/// Who a message mentions, for the Matrix `m.mentions` field.
public struct MentionsState: Hashable, Sendable {
    public var userIDs: Set<String> = []
    public var roomIDs: Set<String> = []
    public var roomAliases: Set<String> = []
    public var hasAtRoomMention = false

    public init(userIDs: Set<String> = [], roomIDs: Set<String> = [], roomAliases: Set<String> = [], hasAtRoomMention: Bool = false) {
        self.userIDs = userIDs
        self.roomIDs = roomIDs
        self.roomAliases = roomAliases
        self.hasAtRoomMention = hasAtRoomMention
    }
}

extension Document {
    /// The users, rooms and `@room` mentioned in the document. Mentions whose
    /// URL is not a Matrix permalink are left out.
    public var mentionsState: MentionsState {
        var state = MentionsState()
        for paragraph in paragraphs {
            for case .mention(let mention) in paragraph.inlines {
                if mention.kind == .atRoom {
                    state.hasAtRoomMention = true
                    continue
                }
                guard let url = mention.url, let permalink = MatrixPermalink(url) else { continue }
                switch permalink.entity {
                case .user(let id): state.userIDs.insert(id)
                case .roomID(let id): state.roomIDs.insert(id)
                case .roomAlias(let alias): state.roomAliases.insert(alias)
                }
            }
        }
        return state
    }
}

extension String {
    /// Decodes `%XX` escapes as UTF-8. Invalid escapes are kept as written.
    func removingPercentEncoding() -> String {
        guard contains("%") else { return self }
        let bytes = Array(utf8)
        var decoded: [UInt8] = []
        decoded.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            if bytes[index] == UInt8(ascii: "%"), index + 2 < bytes.count,
               let high = hexValue(bytes[index + 1]), let low = hexValue(bytes[index + 2]) {
                decoded.append(high << 4 | low)
                index += 3
            } else {
                decoded.append(bytes[index])
                index += 1
            }
        }
        return String(decoding: decoded, as: UTF8.self)
    }
}

private func hexValue(_ byte: UInt8) -> UInt8? {
    switch byte {
    case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
    case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
    case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
    default: nil
    }
}
