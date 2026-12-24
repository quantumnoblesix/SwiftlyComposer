/// Writes a document as CommonMark (with `~~strikethrough~~`, `<u>underline</u>`
/// and `||spoilers||`).
///
/// Paragraphs are separated by a single newline, which ``MarkdownImporter``
/// reads back as separate paragraphs. Empty paragraphs cannot be expressed in
/// Markdown and disappear on a round trip.
///
/// - The **editor** flavor round-trips: line breaks are `\` + newline,
///   mentions are links, and what Markdown has no syntax for (custom emoji,
///   spoilers with a reason, line breaks in headings) is HTML.
/// - The **message** flavor reads well as a plain-text `body`: line breaks are
///   plain newlines, mentions are their display text, custom emoji are their
///   `:shortcode:`, and reasons of spoilers are left out.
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
        var previous: (block: Block, markdown: String)?
        for block in blocks {
            let rendered = render(block, flavor: flavor)
            if let previous {
                // A line with only a tag starts an HTML block, which a blank line ends.
                markdown += isLoneTag(previous.markdown)
                    ? "\n\n"
                    : separator(between: previous.block, and: block, inListItem: inListItem)
            }
            markdown += rendered
            previous = (block, rendered)
        }
        return markdown
    }

    /// Whether the text is a single HTML tag, such as that of a custom emoji.
    private static func isLoneTag(_ markdown: String) -> Bool {
        let text = markdown.trimmingWhitespace()
        return text.hasPrefix("<") && text.firstIndex(of: ">") == text.indices.last
    }

    /// Paragraphs and headings follow each other on the next line. Other blocks need a blank
    /// line so a following paragraph is not read as a lazy continuation; inside
    /// a list item, a nested list may follow its paragraph directly.
    private static func separator(between previous: Block, and next: Block, inListItem: Bool) -> String {
        switch (previous, next) {
        case (.paragraph, .paragraph), (.paragraph, .heading), (.heading, .paragraph), (.heading, .heading):
            return "\n"
        case (.paragraph, .list(let style, let start, _)) where inListItem && (style == .unordered || start == 1),
             (.heading, .list(let style, let start, _)) where inListItem && (style == .unordered || start == 1):
            return "\n"
        default:
            return "\n\n"
        }
    }

    private static func render(_ block: Block, flavor: Flavor) -> String {
        switch block {
        case .paragraph(let inlines):
            return inlineMarkdown(inlines, flavor: flavor)
        case .heading(let level, let inlines):
            let marker = String(repeating: "#", count: level)
            var content = inlineMarkdown(inlines, flavor: flavor, inHeading: true).trimmingWhitespace()
            // Markdown drops `#`s that end a heading.
            if content.hasSuffix("#") { content.insert("\\", at: content.index(before: content.endIndex)) }
            return content.isEmpty ? marker : "\(marker) \(content)"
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
        case spoiler(Spoiler)
        case link(String)
        case format(InlineFormat)

        /// The tags around an inline, outermost first.
        static func tags(for inline: Inline, flavor: Flavor) -> [Tag] {
            var tags: [Tag] = inline.spoiler.map { [.spoiler(flavor == .editor ? $0 : Spoiler())] } ?? []
            if let style = inline.style {
                if let link = style.link { tags.append(.link(link)) }
                tags += style.formats.subtracting([.spoiler]).sorted().map(Tag.format)
            }
            return tags
        }

        func open(code: String) -> String {
            switch self {
            case .spoiler(let spoiler): return spoiler.reason == nil ? "||" : HTMLExporter.spoilerTag(spoiler)
            case .format(.spoiler): return "||"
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
            case .spoiler(let spoiler) where spoiler.reason != nil: return "</span>"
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
    static func inlineMarkdown(_ inlines: [Inline], flavor: Flavor, inHeading: Bool = false) -> String {
        var markdown = ""
        var openTags: [Tag] = []
        var codeContent = ""
        var pendingWhitespace = ""

        func appendDelimiter(_ delimiter: String) {
            // A literal `|` must not run into the `||` of a spoiler.
            if delimiter == "||", markdown.hasSuffix("|"),
               markdown.dropLast().reversed().prefix(while: { $0 == "\\" }).count.isMultiple(of: 2) {
                markdown.insert("\\", at: markdown.index(before: markdown.endIndex))
            }
            markdown += delimiter
        }

        func closeTags(downTo count: Int) {
            while openTags.count > count {
                appendDelimiter(openTags.removeLast().close(code: codeContent))
            }
        }

        /// Closes and opens tags, with the whitespace between two runs outside of both.
        func switchTags(to tags: [Tag], leading: String = "", code: String? = nil) {
            let common = zip(openTags, tags).prefix { $0 == $1 }.count
            closeTags(downTo: common)
            markdown += atLineStart() ? "" : pendingWhitespace + leading
            pendingWhitespace = ""
            if let code { codeContent = code }
            for tag in tags[common...] {
                appendDelimiter(tag.open(code: codeContent))
                openTags.append(tag)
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
                switchTags(to: Tag.tags(for: inline, flavor: flavor), leading: leading, code: isCode ? core : nil)
                if isCode {
                    let needsPadding = core.hasPrefix("`") || core.hasSuffix("`")
                    markdown += needsPadding ? " \(core) " : core
                } else {
                    let startsLine = atLineStart() && !(inHeading && markdown.isEmpty)
                    markdown += escape(core, atLineStart: startsLine, afterPipe: markdown.hasSuffix("|"))
                }
                pendingWhitespace = trailing
            case .lineBreak:
                closeTags(downTo: 0)
                markdown += flavor == .message ? "\n" : inHeading ? "<br>" : "\\\n"
                pendingWhitespace = ""
            case .mention(let mention):
                switchTags(to: Tag.tags(for: inline, flavor: flavor))
                markdown += mentionMarkdown(mention, flavor: flavor)
            case .customEmoji(let emoji):
                switchTags(to: Tag.tags(for: inline, flavor: flavor))
                markdown += flavor == .editor ? HTMLExporter.customEmojiHTML(emoji) : emoji.plainText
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
        let url = escapingCharacterReferences(inURL: url)
        let needsBrackets = url.contains { $0 == " " || $0 == "(" || $0 == ")" }
        guard needsBrackets else { return url }
        return "<" + url.replacing("<", with: "%3C").replacing(">", with: "%3E") + ">"
    }

    /// Whether the `&` at `index` starts something like `&amp;` or `&#38;`, which
    /// Markdown decodes. Any other `&` is left as it is, to keep the text readable.
    private static func startsCharacterReference(_ characters: [Character], at index: Int) -> Bool {
        let rest = characters[(index + 1)...]
        guard let end = rest.firstIndex(where: { !($0.isASCII && ($0.isLetter || $0.isNumber)) && $0 != "#" }) else { return false }
        return end > rest.startIndex && characters[end] == ";"
    }

    /// In a URL, Markdown decodes references before backslash escapes, so `\&` has no effect there.
    private static func escapingCharacterReferences(inURL url: String) -> String {
        guard url.contains("&") else { return url }
        let characters = Array(url)
        return characters.indices.map { index in
            characters[index] == "&" && startsCharacterReference(characters, at: index) ? "&amp;" : String(characters[index])
        }.joined()
    }

    /// Escapes characters that Markdown would read as syntax. At the start of
    /// a line, block markers (`#`, `-`, `+`, `>`, `=`, `1.`) are escaped too.
    /// `afterPipe` tells that the text follows a `|`, with which it could form a `||`.
    static func escape(_ text: String, atLineStart: Bool, afterPipe: Bool = false) -> String {
        let characters = Array(text)
        var result = ""
        for (index, character) in characters.enumerated() {
            let previous = index > 0 ? characters[index - 1] : nil
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            if "\\*`[]<~".contains(character) || character == "|" && isSpoilerMarker(characters, at: index, afterPipe: afterPipe) {
                result += "\\\(character)"
            } else if character == "&", startsCharacterReference(characters, at: index) {
                result += "\\&"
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

    /// Whether the `|` at `index` could be read as part of the `||` of a spoiler. Pipes
    /// with spaces around them, as in `a || b`, can't.
    private static func isSpoilerMarker(_ characters: [Character], at index: Int, afterPipe: Bool) -> Bool {
        let start = characters[..<index].lastIndex { $0 != "|" }.map { $0 + 1 } ?? 0
        let end = characters[index...].firstIndex { $0 != "|" } ?? characters.count
        // What comes before or after the text isn't known here.
        guard start > 0, end < characters.count else { return end - start > 1 || start == 0 && afterPipe }
        return end - start == 2 && !(characters[start - 1].isWhitespace && characters[end].isWhitespace)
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
