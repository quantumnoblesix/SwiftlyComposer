/// Markdown shortcuts the composer converts while typing.
public struct AutoFormatting: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// `- `, `* ` or `+ ` at the start of a line starts a bulleted list.
    public static let bulletList = AutoFormatting(rawValue: 1 << 0)
    /// `1. ` or `1) ` at the start of a line starts a numbered list (from that number).
    public static let orderedList = AutoFormatting(rawValue: 1 << 1)
    /// `> ` at the start of a line starts a quote.
    public static let quote = AutoFormatting(rawValue: 1 << 2)
    /// A line of three backticks, optionally followed by a language, turns into a code block (in that language) on Return.
    public static let codeBlock = AutoFormatting(rawValue: 1 << 3)
    /// `**text**` or `__text__` becomes bold.
    public static let bold = AutoFormatting(rawValue: 1 << 4)
    /// `*text*` or `_text_` becomes italic.
    public static let italic = AutoFormatting(rawValue: 1 << 5)
    /// `~~text~~` becomes strikethrough.
    public static let strikethrough = AutoFormatting(rawValue: 1 << 6)
    /// Text between single backticks becomes inline code.
    public static let inlineCode = AutoFormatting(rawValue: 1 << 7)
    /// `# ` to `###### ` at the start of a line turns it into a heading of that level.
    public static let heading = AutoFormatting(rawValue: 1 << 8)
    /// `||text||` becomes a spoiler.
    public static let spoiler = AutoFormatting(rawValue: 1 << 9)

    public static let blocks: AutoFormatting = [.bulletList, .orderedList, .quote, .codeBlock, .heading]
    public static let inline: AutoFormatting = [.bold, .italic, .strikethrough, .inlineCode, .spoiler]
    public static let all: AutoFormatting = [.blocks, .inline]
}

extension ComposerModel {
    /// Converts a Markdown shortcut that the character just typed completed.
    /// The conversion is its own undo step, so undoing it restores the typed Markdown.
    mutating func autoFormat(afterTyping character: Character) -> ComposerUpdate? {
        guard !autoFormatting.isEmpty, selection.isEmpty else { return nil }
        let cursor = selection.start
        let paragraphIndex = document.paragraphIndex(containing: cursor)
        let paragraph = document.paragraphs[paragraphIndex]
        guard !paragraph.isCodeBlock else { return nil }
        let paragraphStart = document.startOffset(ofParagraph: paragraphIndex)
        let local = cursor - paragraphStart

        if character == " ", let update = autoFormatBlock(paragraphIndex: paragraphIndex, paragraphStart: paragraphStart, local: local) {
            return update
        }
        if "*_~`|".contains(character) {
            return autoFormatInline(closing: character, paragraphIndex: paragraphIndex, paragraphStart: paragraphStart, local: local)
        }
        return nil
    }

    /// `- `, `1. `, `> `, `# ` typed at the very start of a paragraph. In a heading only
    /// `# ` counts, to change its level: "1. Introduction" is a common heading.
    private mutating func autoFormatBlock(paragraphIndex: Int, paragraphStart: Int, local: Int) -> ComposerUpdate? {
        let paragraph = document.paragraphs[paragraphIndex]
        let prefix = paragraph.inlines.slice(from: 0, to: local)
        guard prefix.allSatisfy({ $0.style == .plain }) else { return nil }
        let typed = prefix.renderedText
        guard typed.hasSuffix(" ") else { return nil }
        let marker = typed.dropLast()

        let level = marker.count
        if (1...6).contains(level), marker.allSatisfy({ $0 == "#" }), autoFormatting.contains(.heading), paragraph.headingLevel != level {
            return applyBlockShortcut(paragraphIndex: paragraphIndex, paragraphStart: paragraphStart, local: local) {
                $0.headingLevel = level
            }
        }
        guard paragraph.headingLevel == nil else { return nil }

        var container: BlockContainer?
        if ["-", "*", "+"].contains(marker), autoFormatting.contains(.bulletList), paragraph.listStyle == nil {
            container = .list(.unordered)
        } else if autoFormatting.contains(.orderedList), paragraph.listStyle == nil,
                  let last = marker.last, last == "." || last == ")",
                  marker.count > 1, marker.count <= 10, marker.dropLast().allSatisfy(\.isASCIIDigit),
                  let start = Int(marker.dropLast()) {
            container = .list(.ordered, start: start)
        } else if marker == ">", autoFormatting.contains(.quote), !paragraph.containers.contains(.quote) {
            container = .quote
        }
        guard let container else { return nil }
        return applyBlockShortcut(paragraphIndex: paragraphIndex, paragraphStart: paragraphStart, local: local) {
            $0.containers.insert(container, at: container == .quote ? 0 : $0.containers.count)
        }
    }

    /// Removes the marker before the cursor and changes its paragraph, as one undo step.
    private mutating func applyBlockShortcut(
        paragraphIndex: Int,
        paragraphStart: Int,
        local: Int,
        _ change: (inout Paragraph) -> Void
    ) -> ComposerUpdate {
        history.willEdit(.other, from: snapshot)
        removeText(in: TextRange(start: paragraphStart, end: paragraphStart + local))
        change(&document.paragraphs[paragraphIndex])
        selection = .cursor(paragraphStart)
        history.didEdit(.other, cursor: selection.start)
        return makeUpdate(.replaceAll(document, selection: selection))
    }

    /// `**bold**`, `*italic*`, `~~strike~~`, `` `code` ``, `||spoiler||` closed by the character just typed.
    private mutating func autoFormatInline(closing character: Character, paragraphIndex: Int, paragraphStart: Int, local: Int) -> ComposerUpdate? {
        let candidates: [(marker: String, format: InlineFormat, option: AutoFormatting)] = switch character {
        case "*": [("**", .bold, .bold), ("*", .italic, .italic)]
        case "_": [("__", .bold, .bold), ("_", .italic, .italic)]
        case "~": [("~~", .strikethrough, .strikethrough)]
        case "|": [("||", .spoiler, .spoiler)]
        default: [("`", .inlineCode, .inlineCode)]
        }

        let paragraph = document.paragraphs[paragraphIndex]
        let before = paragraph.inlines.slice(from: 0, to: local)
        // Characters before the cursor with their UTF-16 offsets.
        var characters: [Character] = []
        var offsets: [Int] = []
        var offset = 0
        for character in before.renderedText {
            characters.append(character)
            offsets.append(offset)
            offset += character.utf16.count
        }
        offsets.append(offset)

        for (marker, format, option) in candidates where autoFormatting.contains(option) {
            let markerCharacters = Array(marker)
            let width = markerCharacters.count
            let count = characters.count
            guard count >= width * 2 + 1, Array(characters[(count - width)...]) == markerCharacters else { continue }
            // A single marker must not be the end of a double one (`**`).
            if width == 1, count >= 2, characters[count - 2] == character { continue }

            let contentEnd = count - width
            var opener = contentEnd - width - 1
            while opener >= 0 {
                defer { opener -= 1 }
                guard Array(characters[opener..<(opener + width)]) == markerCharacters else { continue }
                let contentStart = opener + width
                guard contentStart < contentEnd else { continue }
                let content = characters[contentStart..<contentEnd]
                // Like CommonMark: no space just inside the markers, no word character
                // just before the opener, and a single marker isn't half of a double one.
                if content.first!.isWhitespace || content.last!.isWhitespace { continue }
                if content.contains(Inline.lineBreakCharacter) { continue }
                // Of the formats, mentions and custom emoji can only have a spoiler.
                if format != .spoiler, content.contains(Inline.attachmentCharacter) { continue }
                if opener > 0, characters[opener - 1].isLetter || characters[opener - 1].isNumber { continue }
                if width == 1, opener > 0, characters[opener - 1] == character { continue }
                if width == 1, content.first == character { continue }
                // Not inside inline code (except closing inline code itself).
                if format != .inlineCode,
                   before.slice(from: offsets[opener], to: offsets[contentEnd]).contains(where: { $0.style?.formats.contains(.inlineCode) == true }) {
                    continue
                }
                return applyInlineShortcut(
                    format: format,
                    paragraphStart: paragraphStart,
                    openerStart: offsets[opener],
                    contentStart: offsets[contentStart],
                    contentEnd: offsets[contentEnd],
                    closerEnd: offsets[count]
                )
            }
        }
        return nil
    }

    private mutating func applyInlineShortcut(
        format: InlineFormat,
        paragraphStart: Int,
        openerStart: Int,
        contentStart: Int,
        contentEnd: Int,
        closerEnd: Int
    ) -> ComposerUpdate {
        history.willEdit(.other, from: snapshot)
        removeText(in: TextRange(start: paragraphStart + contentEnd, end: paragraphStart + closerEnd))
        document.mapTextStyles(in: TextRange(start: paragraphStart + contentStart, end: paragraphStart + contentEnd)) { style in
            if format == .inlineCode {
                style.formats = [.inlineCode]
            } else {
                style.formats.insert(format)
            }
        }
        removeText(in: TextRange(start: paragraphStart + openerStart, end: paragraphStart + contentStart))
        selection = .cursor(paragraphStart + contentEnd - (contentStart - openerStart))
        // What is typed next continues without the format.
        pendingFormats = [format: false]
        history.didEdit(.other, cursor: selection.start)
        return makeUpdate(.replaceAll(document, selection: selection))
    }

    /// A paragraph that is only ```` ``` ```` (and a language) becomes an empty line of a code block in that language.
    mutating func autoFormatCodeFence() -> Bool {
        guard autoFormatting.contains(.codeBlock), selection.isEmpty else { return false }
        let index = document.paragraphIndex(containing: selection.start)
        let paragraph = document.paragraphs[index]
        let start = document.startOffset(ofParagraph: index)
        guard !paragraph.isCodeBlock, paragraph.headingLevel == nil, selection.start == start + paragraph.length,
              paragraph.inlines.allSatisfy({ $0.style == .plain }) else { return false }
        let text = paragraph.renderedText
        guard text.hasPrefix("```"),
              text.dropFirst(3).allSatisfy({ $0.isLetter || $0.isNumber || "+-#._".contains($0) })
        else { return false }

        let language = BlockContainer.usableCodeLanguage(text.dropFirst(3))
        document.paragraphs[index] = Paragraph(
            containers: paragraph.containers.filter { $0.listStyle == nil } + [.codeBlock(language: language)]
        )
        selection = .cursor(start)
        pendingFormats = [:]
        return true
    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}
