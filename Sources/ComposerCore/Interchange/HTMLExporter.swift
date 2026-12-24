/// Writes a document as HTML.
///
/// - The **editor** flavor round-trips through ``HTMLImporter``: one `<p>` per
///   paragraph, and mentions as `<a data-mention-type=…>` links.
/// - The **message** flavor is what a Matrix `formatted_body` carries:
///   top-level paragraphs are joined with `<br />`, mentions become plain
///   permalinks, and `@room` is plain text.
///
/// Both write headings as `<h1>` to `<h6>`, spoilers as `<span data-mx-spoiler>`
/// and custom emoji as `<img data-mx-emoticon>`.
enum HTMLExporter {
    enum Flavor {
        case editor
        case message
    }

    static func html(for document: Document, flavor: Flavor) -> String {
        guard document.paragraphs != [Paragraph()] else { return "" }
        return render(BlockTree.build(document.paragraphs[...]), context: .root, flavor: flavor)
    }

    private enum Context {
        case root
        case quote
        case listItem
    }

    private static func render(_ blocks: [Block], context: Context, flavor: Flavor) -> String {
        var html = ""
        let paragraphCount = blocks.count { if case .paragraph = $0 { true } else { false } }
        var previousWasParagraph = false

        for block in blocks {
            switch block {
            case .paragraph(let inlines):
                let content = inlineHTML(inlines, flavor: flavor)
                if context == .root, flavor == .message {
                    if previousWasParagraph { html += "<br />" }
                    html += content
                } else if context == .listItem, paragraphCount == 1 {
                    html += content
                } else {
                    html += "<p>\(content)</p>"
                }
                previousWasParagraph = true
                continue
            case .heading(let level, let inlines):
                html += "<h\(level)>\(inlineHTML(inlines, flavor: flavor))</h\(level)>"
            case .quote(let children):
                html += "<blockquote>\(render(children, context: .quote, flavor: flavor))</blockquote>"
            case .list(let style, let start, let items):
                let tag = style == .ordered ? "ol" : "ul"
                let startAttribute = style == .ordered && start != 1 ? " start=\"\(start)\"" : ""
                html += "<\(tag)\(startAttribute)>"
                for item in items {
                    html += "<li>\(render(item, context: .listItem, flavor: flavor))</li>"
                }
                html += "</\(tag)>"
            case .codeBlock(let language, let lines):
                let classAttribute = language.flatMap(BlockContainer.usableCodeLanguage)
                    .map { " class=\"language-\(escapeAttribute($0))\"" } ?? ""
                // A final newline ends the last line, so an empty last line needs one of its own.
                let end = lines.count > 1 && lines.last?.isEmpty == true ? "\n" : ""
                html += "<pre><code\(classAttribute)>\(escapeText(lines.joined(separator: "\n")))\(end)</code></pre>"
            }
            previousWasParagraph = false
        }
        return html
    }

    // MARK: - Inline content

    private enum Tag: Equatable {
        case spoiler(Spoiler)
        case link(String)
        case format(InlineFormat)

        /// The tags around an inline, outermost first. The spoiler comes first so that
        /// a link or a change of format inside it doesn't split it into several.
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
            case .spoiler(let spoiler): HTMLExporter.spoilerTag(spoiler)
            case .link(let url): "<a href=\"\(HTMLExporter.escapeAttribute(url))\">"
            case .format(let format): "<\(HTMLExporter.tagName(for: format))>"
            }
        }

        var close: String {
            switch self {
            case .spoiler: "</span>"
            case .link: "</a>"
            case .format(let format): "</\(HTMLExporter.tagName(for: format))>"
            }
        }
    }

    private static func tagName(for format: InlineFormat) -> String {
        switch format {
        case .bold: "strong"
        case .italic: "em"
        case .underline: "u"
        case .strikethrough: "del"
        case .inlineCode: "code"
        case .spoiler: "span"
        }
    }

    static func spoilerTag(_ spoiler: Spoiler) -> String {
        let reason = spoiler.reason.map { "=\"\(escapeAttribute($0))\"" } ?? ""
        return "<span data-mx-spoiler\(reason)>"
    }

    static func customEmojiHTML(_ emoji: CustomEmoji) -> String {
        let alt = escapeAttribute(emoji.plainText)
        let title = emoji.title.map(escapeAttribute) ?? alt
        return "<img data-mx-emoticon src=\"\(escapeAttribute(emoji.url))\" alt=\"\(alt)\" title=\"\(title)\" height=\"32\" />"
    }

    static func inlineHTML(_ inlines: [Inline], flavor: Flavor) -> String {
        var html = ""
        var openTags: [Tag] = []

        func switchTags(to tags: [Tag]) {
            let common = zip(openTags, tags).prefix { $0 == $1 }.count
            for tag in openTags[common...].reversed() { html += tag.close }
            for tag in tags[common...] { html += tag.open }
            openTags = tags
        }

        for inline in inlines {
            switch inline {
            case .text(let string, _):
                switchTags(to: Tag.tags(for: inline))
                html += escapeText(string)
            case .lineBreak:
                html += "<br />"
            case .mention(let mention):
                switchTags(to: Tag.tags(for: inline))
                html += mentionHTML(mention, flavor: flavor)
            case .customEmoji(let emoji):
                switchTags(to: Tag.tags(for: inline))
                html += customEmojiHTML(emoji)
            }
        }
        switchTags(to: [])
        return html
    }

    private static func mentionHTML(_ mention: Mention, flavor: Flavor) -> String {
        let text = escapeText(mention.displayText)
        switch (flavor, mention.kind) {
        case (.message, .atRoom):
            return text
        case (.message, _):
            guard let url = mention.url else { return text }
            return "<a href=\"\(escapeAttribute(url))\">\(text)</a>"
        case (.editor, let kind):
            let type = switch kind {
            case .user: "user"
            case .room: "room"
            case .atRoom: "at-room"
            }
            let href = escapeAttribute(mention.url ?? "#")
            return "<a href=\"\(href)\" data-mention-type=\"\(type)\" contenteditable=\"false\">\(text)</a>"
        }
    }

    // MARK: - Escaping

    static func escapeText(_ string: String) -> String {
        var result = ""
        result.reserveCapacity(string.utf8.count)
        for character in string {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            default: result.append(character)
            }
        }
        return result
    }

    static func escapeAttribute(_ string: String) -> String {
        escapeText(string).replacing("\"", with: "&quot;")
    }
}
