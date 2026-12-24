/// Writes a document as CommonMark (with `~~strikethrough~~` and `<u>underline</u>`).
///
/// Paragraphs are separated by a single newline, which ``MarkdownImporter``
/// reads back as separate paragraphs. Empty paragraphs cannot be expressed in
/// Markdown and disappear on a round trip.
///
/// - The **editor** flavor round-trips: line breaks are `\` + newline and
///   mentions are links.
/// - The **message** flavor reads well as a plain-text `body`: line breaks are
///   plain newlines and mentions are their display text.
enum MarkdownExporter {
    enum Flavor {
        case editor
        case message
    }

    static func markdown(for document: Document, flavor: Flavor) -> String {
        guard document.paragraphs != [Paragraph()] else { return "" }
        return render(BlockTree.build(document.paragraphs[...]), flavor: flavor, inListItem: false)
    }

    // MARK: - Blocks

    private static func render(_ blocks: [Block], flavor: Flavor, inListItem: Bool) -> String {
        var markdown = ""
        var previous: Block?
        for block in blocks {
            if let previous {
                markdown += separator(between: previous, and: block, inListItem: inListItem)
            }
            markdown += render(block, flavor: flavor)
            previous = block
        }
        return markdown
    }

    /// Paragraphs follow each other on the next line. Other blocks need a blank
    /// line so a following paragraph is not read as a lazy continuation; inside
    /// a list item, a nested list may follow its paragraph directly.
    private static func separator(between previous: Block, and next: Block, inListItem: Bool) -> String {
        switch (previous, next) {
        case (.paragraph, .paragraph):
            return "\n"
        case (.paragraph, .list(let style, let start, _)) where inListItem && (style == .unordered || start == 1):
            return "\n"
        default:
            return "\n\n"
        }
    }

    private static func render(_ block: Block, flavor: Flavor) -> String {
        switch block {
        case .paragraph(let inlines):
            return inlineMarkdown(inlines, flavor: flavor)
        case .quote(let children):
            return prefixLines(of: render(children, flavor: flavor, inListItem: false), first: "> ", rest: "> ")
        case .list(let style, let start, let items):
            return items.enumerated().map { index, item in
                let marker = style == .ordered ? "\(start + index). " : "- "
                let content = render(item, flavor: flavor, inListItem: true)
                return prefixLines(of: content, first: marker, rest: String(repeating: " ", count: marker.count))
            }.joined(separator: "\n")
        case .codeBlock(let language, let lines):
            let code = lines.joined(separator: "\n")
            let fence = String(repeating: "`", count: max(3, longestRun(of: "`", in: code) + 1))
            // Markdown decodes backslash escapes and character references after the fence.
            let info = (language.flatMap(BlockContainer.usableCodeLanguage) ?? "")
                .replacing("\\", with: "\\\\")
                .replacing("&", with: "&amp;")
            return "\(fence)\(info)\n\(code)\n\(fence)"
        }
    }

    /// Prefixes the first line with `first` and every other line with `rest`,
    /// without leaving trailing whitespace on blank lines.
    private static func prefixLines(of text: String, first: String, rest: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { index, line in
            let prefix = index == 0 ? first : rest
            return line.isEmpty ? prefix.trimmingWhitespace() : prefix + line
        }.joined(separator: "\n")
    }

    // MARK: - Inline content

    private enum Tag: Equatable {
        case link(String)
        case format(InlineFormat)

        func open(code: String) -> String {
            switch self {
            case .link: return "["
            case .format(.bold): return "**"
            case .format(.italic): return "*"
            case .format(.underline): return "<u>"
            case .format(.strikethrough): return "~~"
            case .format(.inlineCode): return codeFence(for: code)
            }
        }

        func close(code: String) -> String {
            switch self {
            case .link(let url): return "](\(MarkdownExporter.destination(url)))"
            case .format(.underline): return "</u>"
            default: return open(code: code)
            }
        }

        private func codeFence(for code: String) -> String {
            String(repeating: "`", count: MarkdownExporter.longestRun(of: "`", in: code) + 1)
        }
    }

    /// Emits formatting with a stack of open delimiters. Whitespace at the
    /// edges of a run is moved outside the delimiters, because CommonMark
    /// does not treat `** bold **` as emphasis.
    static func inlineMarkdown(_ inlines: [Inline], flavor: Flavor) -> String {
        var markdown = ""
        var openTags: [Tag] = []
        var codeContent = ""
        var pendingWhitespace = ""

        func closeTags(downTo count: Int) {
            while openTags.count > count {
                markdown += openTags.removeLast().close(code: codeContent)
            }
        }

        func atLineStart() -> Bool {
            markdown.isEmpty || markdown.hasSuffix("\n")
        }

        for inline in inlines {
            switch inline {
            case .text(let string, let style):
                let isCode = style.formats.contains(.inlineCode)
                let (leading, core, trailing) = isCode ? ("", string, "") : string.splitEdgeWhitespace()
                if core.isEmpty {
                    pendingWhitespace += string
                    continue
                }
                let tags = (style.link.map { [Tag.link($0)] } ?? []) + style.formats.sorted().map(Tag.format)
                let common = zip(openTags, tags).prefix { $0 == $1 }.count
                closeTags(downTo: common)
                let whitespace = pendingWhitespace + leading
                markdown += atLineStart() ? "" : whitespace
                pendingWhitespace = ""
                if isCode { codeContent = core }
                for tag in tags[common...] {
                    markdown += tag.open(code: codeContent)
                    openTags.append(tag)
                }
                if isCode {
                    let needsPadding = core.hasPrefix("`") || core.hasSuffix("`")
                    markdown += needsPadding ? " \(core) " : core
                } else {
                    markdown += escape(core, atLineStart: atLineStart())
                }
                pendingWhitespace = trailing
            case .lineBreak:
                closeTags(downTo: 0)
                markdown += flavor == .editor ? "\\\n" : "\n"
                pendingWhitespace = ""
            case .mention(let mention):
                closeTags(downTo: 0)
                markdown += atLineStart() ? "" : pendingWhitespace
                pendingWhitespace = ""
                markdown += mentionMarkdown(mention, flavor: flavor)
            }
        }
        closeTags(downTo: 0)
        markdown += pendingWhitespace
        return markdown
    }

    private static func mentionMarkdown(_ mention: Mention, flavor: Flavor) -> String {
        switch (flavor, mention.kind, mention.url) {
        case (.editor, .user, let url?), (.editor, .room, let url?):
            return "[\(escape(mention.displayText, atLineStart: false))](\(destination(url)))"
        case (.editor, _, _):
            return escape(mention.displayText, atLineStart: false)
        case (.message, _, _):
            return mention.displayText
        }
    }

    // MARK: - Escaping

    static func destination(_ url: String) -> String {
        let needsBrackets = url.contains { $0 == " " || $0 == "(" || $0 == ")" }
        guard needsBrackets else { return url }
        return "<" + url.replacing("<", with: "%3C").replacing(">", with: "%3E") + ">"
    }

    /// Escapes characters that Markdown would read as syntax. At the start of
    /// a line, block markers (`#`, `-`, `+`, `>`, `=`, `1.`) are escaped too.
    static func escape(_ text: String, atLineStart: Bool) -> String {
        let characters = Array(text)
        var result = ""
        for (index, character) in characters.enumerated() {
            let previous = index > 0 ? characters[index - 1] : nil
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            if "\\*`[]<~".contains(character) {
                result += "\\\(character)"
            } else if character == "_" {
                let intraword = (previous?.isLetter == true || previous?.isNumber == true)
                    && (next?.isLetter == true || next?.isNumber == true)
                result += intraword ? "_" : "\\_"
            } else if atLineStart, index == 0, "#-+>=".contains(character) {
                result += "\\\(character)"
            } else if atLineStart, index > 0, character == "." || character == ")",
                      characters[..<index].allSatisfy(\.isNumber) {
                result += "\\\(character)"
            } else {
                result.append(character)
            }
        }
        return result
    }

    static func longestRun(of character: Character, in string: String) -> Int {
        var longest = 0
        var current = 0
        for each in string {
            current = each == character ? current + 1 : 0
            longest = max(longest, current)
        }
        return longest
    }
}

extension String {
    /// Splits off leading and trailing whitespace.
    func splitEdgeWhitespace() -> (leading: String, core: String, trailing: String) {
        let leading = prefix { $0.isWhitespace && $0 != "\u{00A0}" }
        let rest = dropFirst(leading.count)
        let trailingCount = rest.reversed().prefix { $0.isWhitespace && $0 != "\u{00A0}" }.count
        return (String(leading), String(rest.dropLast(trailingCount)), String(rest.suffix(trailingCount)))
    }
}
