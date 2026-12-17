/// The editing engine: a document, a selection, and the operations a
/// composer performs on them.
///
/// Every mutating call returns a ``ComposerUpdate`` that describes what the
/// UI must change. Offsets are UTF-16 offsets into ``Document/renderedText``.
public struct ComposerModel: Sendable {
    public internal(set) var document: Document
    public internal(set) var selection: TextRange

    /// Formats toggled at the cursor that apply to the next typed text.
    /// `true` turns a format on, `false` turns it off.
    var pendingFormats: [InlineFormat: Bool] = [:]
    var history = History()

    /// Turns links into mentions when content is loaded with
    /// ``setContent(html:)`` or ``setContent(markdown:)``. `nil` keeps links as links.
    public var mentionDetector: (any MentionDetector)? = MatrixMentionDetector()

    /// Extra prefixes that start a suggestion, e.g. `["!", "++"]`.
    public var customSuggestionPatterns: [String] = []

    /// The most characters the content may have; typing and pasting stop at
    /// the limit. `nil` for no limit.
    public var characterLimit: Int?

    /// The number of characters of the content, as counted against ``characterLimit``.
    public var characterCount: Int { document.plainText.count }

    /// Markdown shortcuts converted while typing. Set to `[]` for manual
    /// formatting only.
    public var autoFormatting: AutoFormatting = .all

    public init(document: Document = Document(), selection: TextRange? = nil) {
        self.document = document
        self.selection = (selection ?? .cursor(document.length)).clamped(to: document.length)
    }

    /// The content as plain text.
    public var plainText: String { document.plainText }

    /// The style the next typed text gets, including formats toggled at the cursor.
    public var typingStyle: TextStyle { insertionStyle(for: selection) }

    // MARK: - Content

    /// Replaces the whole content and clears the undo history.
    @discardableResult
    public mutating func setContent(_ document: Document, selection: TextRange? = nil) -> ComposerUpdate {
        self.document = document
        self.selection = (selection ?? .cursor(document.length)).clamped(to: document.length)
        pendingFormats = [:]
        history.reset()
        return makeUpdate(.replaceAll(document, selection: self.selection))
    }

    /// Empties the composer and clears the undo history, e.g. after sending.
    @discardableResult
    public mutating func clear() -> ComposerUpdate {
        setContent(Document())
    }

    // MARK: - Selection

    @discardableResult
    public mutating func select(_ range: TextRange) -> ComposerUpdate {
        let range = range.clamped(to: document.length)
        guard range != selection else { return makeUpdate(.keep) }
        selection = range
        pendingFormats = [:]
        history.breakGroup()
        return makeUpdate(.select(range))
    }

    // MARK: - Text

    /// Replaces the selection with `text`, as when typing or pasting.
    @discardableResult
    public mutating func replaceText(_ text: String) -> ComposerUpdate {
        replaceText(in: selection, with: text)
    }

    /// Replaces `range` with `text`. `"\n"` in `text` starts a new paragraph and
    /// ``Inline/lineBreakCharacter`` inserts a line break.
    @discardableResult
    public mutating func replaceText(in range: TextRange, with text: String) -> ComposerUpdate {
        let range = range.clamped(to: document.length)
        var text = text.normalizingLineEndings()
        if let characterLimit, !text.isEmpty {
            let removed = document.slice(range).plainText.count
            let available = max(0, characterLimit - (characterCount - removed))
            if text.count > available { text = String(text.prefix(available)) }
        }
        guard !(range.isEmpty && text.isEmpty) else { return makeUpdate(.keep) }

        let kind: History.EditKind
        let anchors: [Int]
        if text.isEmpty {
            kind = .deleting
            anchors = [range.start, range.end]
        } else if range.isEmpty, text.count == 1, text != "\n" {
            kind = .typing
            anchors = [range.start]
        } else {
            kind = .other
            anchors = []
        }

        let style = insertionStyle(for: range)
        history.willEdit(kind, from: snapshot, anchors: anchors)

        removeText(in: range)
        var cursor = range.start
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if index > 0 {
                splitParagraph(at: cursor)
                cursor += 1
            }
            insert(Inline.make(from: String(line), style: style), at: cursor)
            cursor += line.utf16.count
        }
        normalizeCodeBlocks()

        selection = .cursor(cursor)
        pendingFormats = [:]
        history.didEdit(kind, cursor: cursor, endsGroup: kind == .typing && text.last?.isWhitespace == true)
        if kind == .typing, let character = text.first, let update = autoFormat(afterTyping: character) {
            return update
        }
        return makeUpdate(.replaceAll(document, selection: selection))
    }

    /// Inserts a line break inside the current paragraph (Shift-Enter).
    @discardableResult
    public mutating func insertLineBreak() -> ComposerUpdate {
        replaceText(String(Inline.lineBreakCharacter))
    }

    /// Deletes the selection, or the character before the cursor.
    ///
    /// At the start of a paragraph: a list item leaves its innermost list
    /// (outdenting a nested item), the first paragraph of a quote or code block
    /// leaves that block, and any other paragraph joins the one before it.
    @discardableResult
    public mutating func backspace() -> ComposerUpdate {
        guard selection.isEmpty else { return replaceText(in: selection, with: "") }
        let cursor = selection.start
        let location = document.location(of: cursor)
        let paragraph = document.paragraphs[location.paragraph]

        if location.offset > 0 {
            let length = paragraph.characterLength(endingAt: location.offset)
            return replaceText(in: TextRange(start: cursor - length, end: cursor), with: "")
        }

        if let innermost = paragraph.containers.last {
            let continuesBlock = location.paragraph > 0
                && document.paragraphs[location.paragraph - 1].containers == paragraph.containers
            if innermost.listStyle != nil || !continuesBlock {
                return editBlocks { $0.paragraphs[location.paragraph].containers.removeLast() }
            }
        }

        guard location.paragraph > 0 else { return makeUpdate(.keep) }
        return replaceText(in: TextRange(start: cursor - 1, end: cursor), with: "")
    }

    /// Deletes the selection, or the character after the cursor. At the end of
    /// a paragraph, the next paragraph joins this one.
    @discardableResult
    public mutating func delete() -> ComposerUpdate {
        guard selection.isEmpty else { return replaceText(in: selection, with: "") }
        let cursor = selection.start
        let location = document.location(of: cursor)
        let paragraph = document.paragraphs[location.paragraph]

        if location.offset < paragraph.length {
            let length = paragraph.characterLength(startingAt: location.offset)
            return replaceText(in: TextRange(start: cursor, end: cursor + length), with: "")
        }
        guard location.paragraph < document.paragraphs.count - 1 else { return makeUpdate(.keep) }
        return replaceText(in: TextRange(start: cursor, end: cursor + 1), with: "")
    }

    /// Starts a new paragraph (Enter).
    ///
    /// In an empty list item, quote or code-block paragraph, Enter leaves the
    /// innermost block instead; an empty line in the middle of a code block is kept.
    @discardableResult
    public mutating func enter() -> ComposerUpdate {
        history.willEdit(.other, from: snapshot)
        defer { history.didEdit(.other, cursor: selection.start) }

        if !selection.isEmpty {
            removeText(in: selection)
            selection = .cursor(selection.start)
        }
        if autoFormatCodeFence() {
            return makeUpdate(.replaceAll(document, selection: selection))
        }

        let location = document.location(of: selection.start)
        let paragraph = document.paragraphs[location.paragraph]

        if paragraph.isEmpty, !paragraph.containers.isEmpty {
            let nextIsSameBlock = location.paragraph + 1 < document.paragraphs.count
                && document.paragraphs[location.paragraph + 1].containers == paragraph.containers
            if !(paragraph.isCodeBlock && nextIsSameBlock) {
                document.paragraphs[location.paragraph].containers.removeLast()
                pendingFormats = [:]
                return makeUpdate(.replaceAll(document, selection: selection))
            }
        }

        let carriedFormats = insertionStyle(for: selection).formats
        splitParagraph(at: selection.start)
        selection = .cursor(selection.start + 1)
        pendingFormats = [:]
        if document.paragraphs[location.paragraph + 1].isEmpty {
            for format in carriedFormats { pendingFormats[format] = true }
        }
        return makeUpdate(.replaceAll(document, selection: selection))
    }

    // MARK: - Actions

    /// Applies a toolbar action. Disabled actions do nothing.
    @discardableResult
    public mutating func apply(_ action: ComposerAction) -> ComposerUpdate {
        guard actionState(for: action) != .disabled else { return makeUpdate(.keep) }
        if let format = action.inlineFormat {
            return toggle(format)
        }
        switch action {
        case .orderedList: return toggleList(.ordered)
        case .unorderedList: return toggleList(.unordered)
        case .indent: return indent()
        case .unindent: return unindent()
        case .quote: return toggleQuote()
        case .codeBlock: return toggleCodeBlock()
        case .undo: return undo()
        case .redo: return redo()
        case .link, .bold, .italic, .underline, .strikethrough, .inlineCode: return makeUpdate(.keep)
        }
    }

    // MARK: - Undo

    private mutating func undo() -> ComposerUpdate {
        guard let previous = history.undo(from: snapshot) else { return makeUpdate(.keep) }
        restore(previous)
        return makeUpdate(.replaceAll(document, selection: selection))
    }

    private mutating func redo() -> ComposerUpdate {
        guard let next = history.redo(from: snapshot) else { return makeUpdate(.keep) }
        restore(next)
        return makeUpdate(.replaceAll(document, selection: selection))
    }

    var snapshot: History.Snapshot {
        History.Snapshot(document: document, selection: selection)
    }

    private mutating func restore(_ snapshot: History.Snapshot) {
        document = snapshot.document
        selection = snapshot.selection
        pendingFormats = [:]
    }

    // MARK: - Helpers

    func makeUpdate(_ textUpdate: ComposerUpdate.TextUpdate) -> ComposerUpdate {
        ComposerUpdate(
            textUpdate: textUpdate,
            actionStates: actionStates,
            linkAction: linkAction,
            suggestion: suggestionPattern
        )
    }

    /// Runs a block-level change as one undo step.
    mutating func editBlocks(_ change: (inout Document) -> Void) -> ComposerUpdate {
        history.willEdit(.other, from: snapshot)
        change(&document)
        history.didEdit(.other, cursor: selection.start)
        return makeUpdate(.replaceAll(document, selection: selection))
    }

    /// The paragraphs the selection touches. A non-empty selection that ends at
    /// the very start of a paragraph does not include that paragraph.
    var selectedParagraphs: ClosedRange<Int> {
        let first = document.location(of: selection.start)
        let last = document.location(of: selection.end)
        if !selection.isEmpty, last.offset == 0, last.paragraph > first.paragraph {
            return first.paragraph...(last.paragraph - 1)
        }
        return first.paragraph...last.paragraph
    }

    /// The style for text that replaces `range`.
    ///
    /// Replacing text keeps the style of its first character. At a cursor, text
    /// takes the formats of the character before it (or after it, at the start
    /// of a paragraph) and continues a link only strictly inside it. Formats
    /// toggled at the cursor are applied on top.
    func insertionStyle(for range: TextRange) -> TextStyle {
        let location = document.location(of: range.start)
        let paragraph = document.paragraphs[location.paragraph]
        guard !paragraph.isCodeBlock else { return .plain }

        if !range.isEmpty, location.offset < paragraph.length,
           let style = paragraph.inlines.inline(atCodeUnit: location.offset)?.style {
            return style
        }

        let before = paragraph.inlines.inline(atCodeUnit: location.offset - 1)?.style
        let after = paragraph.inlines.inline(atCodeUnit: location.offset)?.style
        var style = TextStyle(formats: before?.formats ?? (location.offset == 0 ? after?.formats : nil) ?? [])
        if let link = before?.link, link == after?.link {
            style.link = link
        }

        if range == selection, range.isEmpty {
            for (format, isOn) in pendingFormats {
                if isOn { style.formats.insert(format) } else { style.formats.remove(format) }
            }
            if pendingFormats[.inlineCode] == true {
                style.formats = [.inlineCode]
            }
        }
        return style
    }

    /// Deletes `range`. The first paragraph absorbs the rest of the last one.
    mutating func removeText(in range: TextRange) {
        guard !range.isEmpty else { return }
        let first = document.location(of: range.start)
        let last = document.location(of: range.end)
        var paragraph = document.paragraphs[first.paragraph]
        let head = paragraph.inlines.split(at: first.offset).before
        let tail = document.paragraphs[last.paragraph].inlines.split(at: last.offset).after
        paragraph.inlines = (head + tail).normalized()
        document.paragraphs.replaceSubrange(first.paragraph...last.paragraph, with: [paragraph])
    }

    mutating func insert(_ inlines: [Inline], at offset: Int) {
        let location = document.location(of: offset)
        let paragraph = document.paragraphs[location.paragraph]
        document.paragraphs[location.paragraph].inlines = paragraph.inlines
            .replacing(from: location.offset, to: location.offset, with: inlines)
    }

    /// Splits a paragraph in two; both halves keep its containers.
    mutating func splitParagraph(at offset: Int) {
        let location = document.location(of: offset)
        let paragraph = document.paragraphs[location.paragraph]
        let (head, tail) = paragraph.inlines.split(at: location.offset)
        document.paragraphs[location.paragraph].inlines = head
        document.paragraphs.insert(
            Paragraph(containers: paragraph.containers, inlines: tail),
            at: location.paragraph + 1
        )
    }

    /// Makes every code-block paragraph plain text again after an edit merged
    /// or inserted content into it. Line breaks become separate lines, which
    /// keeps offsets unchanged.
    mutating func normalizeCodeBlocks() {
        guard document.paragraphs.contains(where: { $0.isCodeBlock && !$0.isValidCodeLine }) else { return }
        document.paragraphs = document.paragraphs.flatMap { paragraph in
            paragraph.isCodeBlock && !paragraph.isValidCodeLine ? paragraph.convertedToCodeLines() : [paragraph]
        }
    }
}
