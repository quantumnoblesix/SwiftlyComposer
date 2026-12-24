/// A compact text notation for a document and its selection, used by tests
/// and debugging output.
///
/// One line per paragraph. A line starts with its containers, outermost
/// first and separated by spaces: `>` quote, `-` bullet item, `1.` numbered
/// item (`3.` for a list starting at 3), and ```` ``` ```` code line (```` ```swift ````
/// for a code block with a language). A heading then has its level: `h1.` to `h6.`.
/// The content follows:
///
/// - Formats: `<b>`, `<i>`, `<u>`, `<s>`, `<code>`, and links as `<a href="…">`.
/// - Spoilers: `<spoiler>`, or `<spoiler reason="…">`. They also hold mentions and custom emoji.
/// - Line breaks: `<br>`. Mentions: `<@Display Name>`. Custom emoji: `<:shortcode:>`, without
///   their URL. Any other `<` is literal text.
/// - Selection: `|` is a cursor; `{…}|` is a selected range.
///
/// Example: `> - he<b>{llo}|</b>` is a bullet item in a quote with "llo" bold and selected.
enum DebugMarkup {
    private static func token(for container: BlockContainer) -> String {
        switch container {
        case .quote: ">"
        case .list(.unordered, _): "-"
        case .list(.ordered, let start): "\(start)."
        case .codeBlock(let language): "```\(language ?? "")"
        }
    }

    /// Reads one container token (`>`, `-`, `N.`, ```` ``` ```` or ```` ```language ````) followed by a space or the end of the line.
    private static func readContainer(from line: inout Substring) -> BlockContainer? {
        let word = line.prefix { $0 != " " }
        let container: BlockContainer
        switch word {
        case ">": container = .quote
        case "-": container = .list(.unordered)
        case "```": container = .codeBlock()
        case _ where word.hasPrefix("```"):
            guard let language = BlockContainer.usableCodeLanguage(word.dropFirst(3)) else { return nil }
            container = .codeBlock(language: language)
        default:
            guard word.hasSuffix("."), let start = Int(word.dropLast()) else { return nil }
            container = .list(.ordered, start: start)
        }
        line = line.dropFirst(word.count)
        if line.hasPrefix(" ") { line = line.dropFirst() }
        return container
    }

    /// Reads `h1.` to `h6.` followed by a space or the end of the line.
    private static func readHeadingLevel(from line: inout Substring) -> Int? {
        let word = line.prefix { $0 != " " }
        guard word.count == 3, word.hasPrefix("h"), word.hasSuffix("."),
              let level = Int(word.dropFirst().dropLast()), (1...6).contains(level) else { return nil }
        line = line.dropFirst(word.count)
        if line.hasPrefix(" ") { line = line.dropFirst() }
        return level
    }

    private enum Tag: Equatable {
        case spoiler(Spoiler)
        case link(String)
        case format(InlineFormat)

        /// The tags around an inline, outermost first.
        static func tags(for inline: Inline) -> [Tag] {
            var tags: [Tag] = inline.spoiler.map { [.spoiler($0)] } ?? []
            if let style = inline.style {
                if let link = style.link { tags.append(.link(link)) }
                tags += style.formats.subtracting([.spoiler]).sorted().map(Tag.format)
            }
            return tags
        }

        var open: String {
            switch self {
            case .spoiler(let spoiler): spoiler.reason.map { "<spoiler reason=\"\($0)\">" } ?? "<spoiler>"
            case .link(let url): "<a href=\"\(url)\">"
            case .format(let format): "<\(DebugMarkup.name(of: format))>"
            }
        }

        var close: String {
            switch self {
            case .spoiler: "</spoiler>"
            case .link: "</a>"
            case .format(let format): "</\(DebugMarkup.name(of: format))>"
            }
        }
    }

    private static func name(of format: InlineFormat) -> String {
        switch format {
        case .bold: "b"
        case .italic: "i"
        case .underline: "u"
        case .strikethrough: "s"
        case .inlineCode: "code"
        case .spoiler: "spoiler"
        }
    }

    // MARK: - Rendering

    static func render(_ document: Document, selection: TextRange?) -> String {
        var lines: [String] = []
        var paragraphStart = 0

        for paragraph in document.paragraphs {
            var content = ""
            var openTags: [Tag] = []
            var lastMarker = -1

            func markers(at position: Int) {
                guard let selection, position != lastMarker else { return }
                lastMarker = position
                if selection.isEmpty {
                    if position == selection.start { content += "|" }
                } else {
                    if position == selection.start { content += "{" }
                    if position == selection.end { content += "}|" }
                }
            }

            func switchTags(to tags: [Tag]) {
                let common = zip(openTags, tags).prefix { $0 == $1 }.count
                for tag in openTags[common...].reversed() { content += tag.close }
                for tag in tags[common...] { content += tag.open }
                openTags = tags
            }

            var position = paragraphStart
            for inline in paragraph.inlines {
                switch inline {
                case .text(let string, _):
                    switchTags(to: Tag.tags(for: inline))
                    markers(at: position)
                    var remaining = string
                    var start = position
                    let end = position + string.utf16.count
                    for marker in [selection?.start, selection?.end].compactMap({ $0 }).sorted()
                    where marker > start && marker < end {
                        let (head, tail) = remaining.split(atUTF16Offset: marker - start)
                        content += head
                        markers(at: marker)
                        remaining = tail
                        start = marker
                    }
                    content += remaining
                case .lineBreak:
                    switchTags(to: [])
                    markers(at: position)
                    content += "<br>"
                case .mention(let mention):
                    switchTags(to: Tag.tags(for: inline))
                    markers(at: position)
                    content += "<@\(mention.displayText)>"
                case .customEmoji(let emoji):
                    switchTags(to: Tag.tags(for: inline))
                    markers(at: position)
                    content += "<\(emoji.plainText)>"
                }
                position += inline.length
            }
            markers(at: position)
            switchTags(to: [])

            let heading = paragraph.headingLevel.map { ["h\($0)."] } ?? []
            let prefix = (paragraph.containers.map(token(for:)) + heading).joined(separator: " ")
            lines.append([prefix, content].filter { !$0.isEmpty }.joined(separator: " "))
            paragraphStart = position + 1
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Parsing

    static func parse(_ markup: String) -> (Document, TextRange?) {
        var paragraphs: [Paragraph] = []
        var selectionStart: Int?
        var selectionEnd: Int?
        var offset = 0

        for (index, rawLine) in markup.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if index > 0 { offset += 1 }
            var line = rawLine[...]

            var containers: [BlockContainer] = []
            while let container = readContainer(from: &line) {
                containers.append(container)
            }

            let headingLevel = readHeadingLevel(from: &line)

            var inlines: [Inline] = []
            var formats: Set<InlineFormat> = []
            var link: String?
            var spoiler: Spoiler?
            var cursor = line.startIndex
            while cursor < line.endIndex {
                let character = line[cursor]
                cursor = line.index(after: cursor)
                switch character {
                case "{":
                    selectionStart = offset
                case "}":
                    break
                case "|":
                    selectionEnd = offset
                    if selectionStart == nil { selectionStart = offset }
                case "<" where readTag(in: line, from: cursor) != nil:
                    let (tag, next) = readTag(in: line, from: cursor)!
                    cursor = next
                    if tag == "br" {
                        inlines.append(.lineBreak)
                        offset += 1
                    } else if tag.hasPrefix("@") {
                        inlines.append(.mention(Mention(kind: .user, url: nil, displayText: String(tag.dropFirst()), spoiler: spoiler)))
                        offset += 1
                    } else if tag.hasPrefix(":") {
                        let shortcode = String(tag.dropFirst().dropLast())
                        inlines.append(.customEmoji(CustomEmoji(shortcode: shortcode, url: "mxc://example.org/\(shortcode)", spoiler: spoiler)))
                        offset += 1
                    } else if tag == "spoiler" {
                        spoiler = Spoiler()
                    } else if tag.hasPrefix("spoiler reason=\"") {
                        spoiler = Spoiler(reason: String(tag.dropFirst(16).dropLast()))
                    } else if tag == "/spoiler" {
                        spoiler = nil
                    } else if tag.hasPrefix("a href=\"") {
                        link = String(tag.dropFirst(8).dropLast())
                    } else if tag == "/a" {
                        link = nil
                    } else if tag.hasPrefix("/"), let format = format(named: String(tag.dropFirst())) {
                        formats.remove(format)
                    } else if let format = format(named: tag) {
                        formats.insert(format)
                    }
                default:
                    var style = TextStyle(formats: formats, link: link)
                    style.spoiler = spoiler
                    inlines.append(.text(String(character), style))
                    offset += character.utf16.count
                }
            }
            paragraphs.append(Paragraph(containers: containers, headingLevel: headingLevel, inlines: inlines))
        }

        let selection = selectionStart.map { TextRange(start: $0, end: selectionEnd ?? $0) }
        return (Document(paragraphs: paragraphs), selection)
    }

    /// Reads a known tag starting after `<`. Anything else is literal text.
    private static func readTag(in line: Substring, from start: Substring.Index) -> (String, Substring.Index)? {
        // A quoted reason or URL may contain `>`.
        let end = line[start...].hasPrefix("spoiler reason=\"") ? line[start...].firstRange(of: "\">")?.lowerBound : start
        guard let end, let close = line[end...].firstIndex(of: ">") else { return nil }
        let tag = String(line[start..<close])
        let name = tag.hasPrefix("/") ? String(tag.dropFirst()) : tag
        let isEmoji = tag.count > 2 && tag.hasPrefix(":") && tag.hasSuffix(":")
        let known = tag == "br" || tag.hasPrefix("@") || tag.hasPrefix("a href=\"") || tag == "/a"
            || isEmoji || tag.hasPrefix("spoiler reason=\"")
            || format(named: name) != nil
        return known ? (tag, line.index(after: close)) : nil
    }

    private static func format(named name: String) -> InlineFormat? {
        InlineFormat.allCases.first { self.name(of: $0) == name }
    }
}

extension ComposerModel {
    /// Creates a model from ``DebugMarkup`` notation.
    init(debugMarkup: String) {
        let (document, selection) = DebugMarkup.parse(debugMarkup)
        self.init(document: document, selection: selection)
    }

    /// The document and selection in ``DebugMarkup`` notation.
    var debugMarkup: String {
        DebugMarkup.render(document, selection: selection)
    }
}

extension Document {
    /// A compact notation of the document for debugging: one line per paragraph,
    /// block markers (`>`, `-`, `1.`, ` ``` `, `h1.`) then content with HTML-like tags.
    public var debugDescription: String {
        DebugMarkup.render(self, selection: nil)
    }
}
