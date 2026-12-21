/// What a link turns out to be when a ``MentionRule`` recognises it.
public struct MentionMatch: Hashable, Sendable {
    public var kind: Mention.Kind
    /// The mentioned user or room, e.g. `@alice:example.org` or `#room:example.org`,
    /// reported in ``MentionsState``. `nil` when the rule can't tell.
    public var id: String?

    public init(kind: Mention.Kind, id: String? = nil) {
        self.kind = kind
        self.id = id
    }
}

/// A way to recognise a mention in a link, for ``MentionRules``.
///
/// ```swift
/// var rules = MentionRule.defaults                       // Matrix permalinks
/// rules.append(.urlPrefix("https://chat.example.com/u/", kind: .user))
/// rules.append(.urlPattern(#"^myapp://room/(.+)$"#, kind: .room))
/// composer.mentionRules = rules
/// ```
public struct MentionRule: Sendable {
    private let match: @Sendable (String) -> MentionMatch?

    /// A rule that recognises links with your own code.
    public init(_ match: @escaping @Sendable (_ url: String) -> MentionMatch?) {
        self.match = match
    }

    /// The match for `url`, if this rule recognises it.
    public func match(url: String) -> MentionMatch? {
        match(url)
    }

    /// Matrix user and room permalinks (`https://matrix.to/#/…` and `matrix:` URIs).
    /// Event permalinks are ordinary links.
    public static let matrixPermalinks = MentionRule { url in
        guard let permalink = MatrixPermalink(url), permalink.eventID == nil else { return nil }
        switch permalink.entity {
        case .user(let id): return MentionMatch(kind: .user, id: id)
        case .roomAlias(let alias): return MentionMatch(kind: .room, id: alias)
        case .roomID(let id): return MentionMatch(kind: .room, id: id)
        }
    }

    /// Links that start with `prefix`; the rest of the link is the mentioned ID.
    public static func urlPrefix(_ prefix: String, kind: Mention.Kind) -> MentionRule {
        MentionRule { url in
            guard url.hasPrefix(prefix), url.count > prefix.count else { return nil }
            return MentionMatch(kind: kind, id: String(url.dropFirst(prefix.count)).removingPercentEncoding())
        }
    }

    /// Links that match the regular expression `pattern` in full; its first capture
    /// group, if any, is the mentioned ID. An invalid pattern matches nothing.
    public static func urlPattern(_ pattern: String, kind: Mention.Kind) -> MentionRule {
        MentionRule { url in
            guard let regex = try? Regex(pattern), let found = try? regex.wholeMatch(in: url) else { return nil }
            let id = found.output.count > 1 ? found.output[1].substring.map(String.init) : nil
            return MentionMatch(kind: kind, id: id)
        }
    }

    /// The rules used when the app sets none: Matrix permalinks.
    public static var defaults: [MentionRule] { [.matrixPermalinks] }
}

/// A ``MentionDetector`` made of rules, tried in order; the first that recognises a
/// link decides.
public struct MentionRules: MentionDetector {
    public var rules: [MentionRule]

    public init(_ rules: [MentionRule] = MentionRule.defaults) {
        self.rules = rules
    }

    public func mentionKind(forURL url: String) -> Mention.Kind? {
        mentionMatch(forURL: url)?.kind
    }

    public func mentionMatch(forURL url: String) -> MentionMatch? {
        for rule in rules {
            if let match = rule.match(url: url) { return match }
        }
        return nil
    }
}
