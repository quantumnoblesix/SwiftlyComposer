/// A compact text notation for a document and its selection, used by tests
/// and debugging output.
///
/// One line per paragraph. A line starts with its containers, outermost
/// first and separated by spaces: `>` quote, `-` bullet item, `1.` numbered
/// item (`3.` for a list starting at 3), and ```` ``` ```` code line (```` ```swift ````
/// for a code block with a language). The content follows:
///
/// - Formats: `<b>`, `<i>`, `<u>`, `<s>`, `<code>`, and links as `<a href="…">`.
/// - Line breaks: `<br>`. Mentions: `<@Display Name>`. Any other `<` is literal text.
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

    private enum Tag: Equatable {
        case link(String)
        case format(InlineFormat)

        var open: String {
            switch self {
            case .link(let url): "<a href=\"\(url)\">"
            case .format(let format): "<\(DebugMarkup.name(of: format))>"
            }
        }

        var close: String {
            switch self {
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
                case .text(let string, let style):
                    switchTags(to: (style.link.map { [Tag.link($0)] } ?? []) + style.formats.sorted().map(Tag.format))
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
                    switchTags(to: [])
                    markers(at: position)
                    content += "<@\(mention.displayText)>"
                }
                position += inline.length
            }
            markers(at: position)
            switchTags(to: [])

            let prefix = paragraph.containers.map(token(for:)).joined(separator: " ")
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

            var inlines: [Inline] = []
            var formats: Set<InlineFormat> = []
            var link: String?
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
                        inlines.append(.mention(Mention(kind: .user, url: nil, displayText: String(tag.dropFirst()))))
                        offset += 1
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
                    inlines.append(.text(String(character), TextStyle(formats: formats, link: link)))
                    offset += character.utf16.count
                }
            }
            paragraphs.append(Paragraph(containers: containers, inlines: inlines))
        }

        let selection = selectionStart.map { TextRange(start: $0, end: selectionEnd ?? $0) }
        return (Document(paragraphs: paragraphs), selection)
    }

    /// Reads a known tag starting after `<`. Anything else is literal text.
    private static func readTag(in line: Substring, from start: Substring.Index) -> (String, Substring.Index)? {
        guard let close = line[start...].firstIndex(of: ">") else { return nil }
        let tag = String(line[start..<close])
        let name = tag.hasPrefix("/") ? String(tag.dropFirst()) : tag
        let known = tag == "br" || tag.hasPrefix("@") || tag.hasPrefix("a href=\"") || tag == "/a"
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
    /// block markers (`>`, `-`, `1.`, ` ``` `) then content with HTML-like tags.
    public var debugDescription: String {
        DebugMarkup.render(self, selection: nil)
    }
}
