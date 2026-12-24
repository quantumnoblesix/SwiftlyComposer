extension ComposerModel {
    // MARK: - State

    /// What a link button should offer at the current selection.
    public var linkAction: LinkAction {
        let paragraphs = selectedParagraphs.map { document.paragraphs[$0] }
        if paragraphs.allSatisfy(\.isCodeBlock) || activeFormats.contains(.inlineCode) {
            return .disabled
        }
        if !selection.isEmpty, containsAtom(in: selection) {
            return .disabled
        }
        if let link = links(touching: selection).first {
            return .edit(url: link.url)
        }
        if selection.isEmpty || renderedText(in: selection).allSatisfy(\.isWhitespace) {
            return .createWithText
        }
        return .create
    }

    // MARK: - Editing

    /// Links the selection to `url`, or changes the URL of the links the
    /// selection touches. Does nothing when there is no text to link.
    /// URLs without a scheme get `https://` (or `mailto:` for email addresses).
    @discardableResult
    public mutating func setLink(_ url: String) -> ComposerUpdate {
        let url = Self.normalizedLinkURL(url)
        guard !url.isEmpty else { return makeUpdate(.keep) }

        switch linkAction {
        case .disabled, .createWithText:
            return makeUpdate(.keep)
        case .edit:
            let links = links(touching: selection)
            return editBlocks { document in
                for link in links {
                    document.mapTextStyles(in: link.range) { style in
                        if style.link == link.url { style.link = url }
                    }
                }
            }
        case .create:
            let range = selection
            return editBlocks { document in
                document.mapTextStyles(in: range) { $0.link = url }
            }
        }
    }

    /// Inserts `text` linked to `url` in place of the selection. When the
    /// selection touches a link, that whole link is replaced, so its text and
    /// URL can be edited together.
    ///
    /// `text` is cut to the room ``characterLimit`` leaves, but never to less
    /// than the length of the text it replaces, so a link in content over the
    /// limit can still be edited.
    @discardableResult
    public mutating func setLink(_ url: String, text: String) -> ComposerUpdate {
        let url = Self.normalizedLinkURL(url)
        var text = String(text.removingAttachmentCharacters().map { $0 == "\n" || $0 == Inline.lineBreakCharacter ? " " : $0 })
        guard !url.isEmpty, !text.isEmpty else { return makeUpdate(.keep) }

        let range: TextRange
        switch linkAction {
        case .disabled:
            return makeUpdate(.keep)
        case .edit:
            range = links(touching: selection).first?.range ?? selection
        case .create, .createWithText:
            range = selection
        }
        if let room = characterRoom(replacing: range) {
            text = String(text.prefix(max(room, document.slice(range).plainText.count)))
            guard !text.isEmpty else { return makeUpdate(.keep) }
        }
        var style = insertionStyle(for: range)
        style.link = url
        return replace(range, with: [.text(text, style)])
    }

    /// Removes the links the selection touches, keeping their text.
    @discardableResult
    public mutating func removeLinks() -> ComposerUpdate {
        let links = links(touching: selection)
        guard !links.isEmpty else { return makeUpdate(.keep) }
        return editBlocks { document in
            for link in links {
                document.mapTextStyles(in: link.range) { style in
                    if style.link == link.url { style.link = nil }
                }
            }
        }
    }

    // MARK: - Helpers

    static func normalizedLinkURL(_ url: String) -> String {
        let url = url.trimmingWhitespace()
        guard !url.isEmpty else { return "" }
        if url.contains("://") { return url }
        // A scheme such as `mailto:` or `matrix:`, but not a host with a port (`localhost:8080`).
        if let colon = url.firstIndex(of: ":"),
           let first = url.first, first.isLetter,
           url[..<colon].allSatisfy({ $0.isLetter || $0.isNumber || "+-.".contains($0) }),
           url[url.index(after: colon)...].first?.isNumber != true {
            return url
        }
        let isEmail = url.contains("@") && !url.contains("/")
            && url.split(separator: "@").last?.contains(".") == true
        return (isEmail ? "mailto:" : "https://") + url
    }

    struct LinkRun: Equatable {
        var range: TextRange
        var url: String
    }

    /// Whole links that overlap `range`; a cursor touches a link it is inside or next to.
    func links(touching range: TextRange) -> [LinkRun] {
        var result: [LinkRun] = []
        var paragraphStart = 0
        for paragraph in document.paragraphs {
            var position = paragraphStart
            var current: LinkRun?
            func finish() {
                guard let run = current else { return }
                current = nil
                let touches = range.isEmpty
                    ? run.range.start <= range.start && range.start <= run.range.end
                    : run.range.start < range.end && range.start < run.range.end
                if touches { result.append(run) }
            }
            for inline in paragraph.inlines {
                let end = position + inline.length
                if let url = inline.style?.link {
                    if let run = current, run.url == url {
                        current = LinkRun(range: TextRange(start: run.range.start, end: end), url: url)
                    } else {
                        finish()
                        current = LinkRun(range: TextRange(start: position, end: end), url: url)
                    }
                } else {
                    finish()
                }
                position = end
            }
            finish()
            paragraphStart = position + 1
        }
        return result
    }

    /// Whether `range` contains a mention or a custom emoji.
    func containsAtom(in range: TextRange) -> Bool {
        let first = document.location(of: range.start)
        let last = document.location(of: range.end)
        for index in first.paragraph...last.paragraph {
            let paragraph = document.paragraphs[index]
            let start = index == first.paragraph ? first.offset : 0
            let end = index == last.paragraph ? last.offset : paragraph.length
            if paragraph.inlines.slice(from: start, to: end).contains(where: \.isAtom) { return true }
        }
        return false
    }

    func renderedText(in range: TextRange) -> String {
        let utf16 = document.renderedText.utf16
        let start = utf16.index(utf16.startIndex, offsetBy: range.start)
        let end = utf16.index(utf16.startIndex, offsetBy: range.end)
        return String(utf16[start..<end]) ?? ""
    }

    /// Replaces `range` with `inlines` as one undo step and puts the cursor after them.
    mutating func replace(_ range: TextRange, with inlines: [Inline]) -> ComposerUpdate {
        let inlines = inlines.removingAttachmentCharacters()
        history.willEdit(.other, from: snapshot)
        removeText(in: range)
        insert(inlines, at: range.start)
        normalizeCodeBlocks()
        selection = .cursor(range.start + inlines.length)
        pendingFormats = [:]
        history.didEdit(.other, cursor: selection.start)
        return makeUpdate(.replaceAll(document, selection: selection))
    }
}
