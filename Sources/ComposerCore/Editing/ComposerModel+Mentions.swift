extension ComposerModel {
    // MARK: - Mentions

    /// Inserts a mention in place of `suggestion` (the typed `@ali`) or of the
    /// selection, followed by a space unless one is already there.
    /// In a code block the mention's display text is inserted instead.
    ///
    /// The mention is inserted whole even when it exceeds ``characterLimit``,
    /// but the space is left out when there is no room for it.
    @discardableResult
    public mutating func insertMention(_ mention: Mention, replacing suggestion: SuggestionPattern? = nil) -> ComposerUpdate {
        let range = (suggestion?.range ?? selection).clamped(to: document.length)
        let start = document.location(of: range.start)
        if document.paragraphs[start.paragraph].isCodeBlock {
            return replace(range, with: [.text(mention.displayText, .plain)])
        }

        let end = document.location(of: range.end)
        let endParagraph = document.paragraphs[end.paragraph]
        let spaceFollows = end.offset < endParagraph.length
            && endParagraph.renderedText.character(atUTF16Offset: end.offset)?.isWhitespace == true

        let hasRoomForSpace = characterRoom(replacing: range).map { $0 > mention.displayText.count } ?? true
        let addsSpace = !spaceFollows && hasRoomForSpace
        let update = replace(range, with: [.mention(mention)] + (addsSpace ? [.text(" ", .plain)] : []))
        guard spaceFollows else { return update }
        selection = .cursor(selection.start + 1)
        return makeUpdate(.replaceAll(document, selection: selection))
    }

    /// Inserts an `@room` mention in place of `suggestion` or of the selection.
    @discardableResult
    public mutating func insertAtRoomMention(replacing suggestion: SuggestionPattern? = nil) -> ComposerUpdate {
        insertMention(Mention(kind: .atRoom, url: nil, displayText: "@room"), replacing: suggestion)
    }

    /// The users, rooms and `@room` the content mentions.
    public var mentionsState: MentionsState { document.mentionsState(using: mentionDetector) }

    // MARK: - Suggestions

    /// The suggestion being typed at the cursor.
    ///
    /// The word around the cursor (delimited by whitespace, line breaks and
    /// mentions) is a suggestion when it starts with `@`, `#`, `:`, a custom
    /// prefix, or `/` at the very start of the message. Nothing is suggested
    /// for a selection, in code, or in a link.
    public var suggestionPattern: SuggestionPattern? {
        guard selection.isEmpty else { return nil }
        let location = document.location(of: selection.start)
        let paragraph = document.paragraphs[location.paragraph]
        guard !paragraph.isCodeBlock else { return nil }

        // Characters of the paragraph with their UTF-16 offsets.
        var characters: [(character: Character, offset: Int)] = []
        var offset = 0
        for character in paragraph.renderedText {
            characters.append((character, offset))
            offset += character.utf16.count
        }
        func isBoundary(_ character: Character) -> Bool {
            character.isWhitespace || character == Inline.attachmentCharacter
        }

        let cursorIndex = characters.firstIndex { $0.offset >= location.offset } ?? characters.count
        var startIndex = cursorIndex
        while startIndex > 0, !isBoundary(characters[startIndex - 1].character) { startIndex -= 1 }
        var endIndex = cursorIndex
        while endIndex < characters.count, !isBoundary(characters[endIndex].character) { endIndex += 1 }
        guard startIndex < endIndex else { return nil }

        let localStart = characters[startIndex].offset
        let localEnd = endIndex < characters.count ? characters[endIndex].offset : paragraph.length

        let styles = paragraph.inlines.slice(from: localStart, to: localEnd).compactMap(\.style)
        guard !styles.contains(where: { $0.link != nil || $0.formats.contains(.inlineCode) }) else { return nil }

        let word = String(characters[startIndex..<endIndex].map(\.character))
        let paragraphStart = document.startOffset(ofParagraph: location.paragraph)
        let range = TextRange(start: paragraphStart + localStart, end: paragraphStart + localEnd)

        let key: SuggestionKey
        if let custom = customSuggestionPatterns.filter({ !$0.isEmpty && word.hasPrefix($0) }).max(by: { $0.count < $1.count }) {
            key = .custom(custom)
        } else {
            switch word.first {
            case "@": key = .at
            case "#": key = .hash
            case ":": key = .colon
            case "/" where range.start == 0: key = .slash
            default: return nil
            }
        }
        return SuggestionPattern(key: key, text: String(word.dropFirst(key.prefix.count)), range: range)
    }

    /// Replaces a suggestion, key included, with `text`, e.g. an emoji for
    /// `:smi` or a command for `/sh`.
    @discardableResult
    public mutating func replaceText(of suggestion: SuggestionPattern, with text: String, appendSpace: Bool = true) -> ComposerUpdate {
        replaceText(in: suggestion.range, with: appendSpace ? text + " " : text)
    }

    /// Completes the `/command` being typed with `/name `.
    @discardableResult
    public mutating func setCommand(_ name: String) -> ComposerUpdate {
        guard let suggestion = suggestionPattern, suggestion.key == .slash else { return makeUpdate(.keep) }
        return replaceText(of: suggestion, with: "/" + name)
    }

    /// Whether the message is a slash command (starts with one `/`), so the UI
    /// can turn autocorrection off.
    public var isComposingCommand: Bool {
        let text = document.paragraphs[0].renderedText
        return text.hasPrefix("/") && !text.hasPrefix("//")
    }
}

extension String {
    /// The character that starts at a UTF-16 offset.
    func character(atUTF16Offset offset: Int) -> Character? {
        let index = utf16.index(utf16.startIndex, offsetBy: offset)
        return self[index...].first
    }
}
