import Markdown

/// Builds paragraphs from Markdown (CommonMark with GitHub extensions).
///
/// Chat-oriented choices:
/// - A single newline (a CommonMark soft break) starts a new paragraph, as
///   typed in a composer; a hard break (`\` or two spaces) is a line break.
/// - Headings become paragraphs, thematic breaks are dropped, and table rows
///   become paragraphs of cells separated by ` | `.
/// - Inline `<u>`/`<ins>` and `<br>` are understood; HTML blocks go through
///   ``HTMLImporter``.
struct MarkdownImporter {
    private var paragraphs: [Paragraph] = []
    private var containers: [BlockContainer] = []
    private var inlines: [Inline] = []
    private var underlineDepth = 0

    /// Converts Markdown to paragraphs. Never returns an empty array.
    static func paragraphs(from markdown: String) -> [Paragraph] {
        var importer = MarkdownImporter()
        let document = Markdown.Document(parsing: markdown.normalizingLineEndings())
        for block in document.children {
            importer.visitBlock(block)
        }
        return importer.paragraphs.isEmpty ? [Paragraph()] : importer.paragraphs
    }

    // MARK: - Blocks

    private mutating func visitBlock(_ markup: any Markup) {
        switch markup {
        case let paragraph as Markdown.Paragraph:
            visitInlines(of: paragraph)
        case let heading as Heading:
            visitInlines(of: heading)
        case let quote as BlockQuote:
            containers.append(.quote)
            visitChildren(of: quote)
            containers.removeLast()
        case let list as UnorderedList:
            for item in list.listItems {
                visitItem(item, container: .list(.unordered))
            }
        case let list as OrderedList:
            for item in list.listItems {
                visitItem(item, container: .list(.ordered, start: Int(list.startIndex)))
            }
        case let code as CodeBlock:
            var text = code.code
            if text.hasSuffix("\n") { text.removeLast() }
            let language = code.language?.split(whereSeparator: \.isWhitespace).first
                .flatMap { BlockContainer.usableCodeLanguage($0) }
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                paragraphs.append(Paragraph(containers: containers + [.codeBlock(language: language)], inlines: [.text(String(line), .plain)]))
            }
        case let html as HTMLBlock:
            let imported = HTMLImporter.paragraphs(from: html.rawHTML)
            guard imported != [Paragraph()] else { return }
            for paragraph in imported {
                paragraphs.append(Paragraph(containers: containers + paragraph.containers, inlines: paragraph.inlines))
            }
        case let table as Markdown.Table:
            let rows = [Array(table.head.cells)] + table.body.rows.map { Array($0.cells) }
            for row in rows {
                for (index, cell) in row.enumerated() {
                    if index > 0 { inlines.append(.text(" | ", .plain)) }
                    visitInlineChildren(of: cell, style: .plain)
                }
                flushParagraph()
            }
        case is ThematicBreak:
            break
        default:
            visitChildren(of: markup)
        }
    }

    private mutating func visitChildren(of markup: any Markup) {
        let before = paragraphs.count
        for child in markup.children {
            visitBlock(child)
        }
        if paragraphs.count == before, !containers.isEmpty {
            paragraphs.append(Paragraph(containers: containers))
        }
    }

    private mutating func visitItem(_ item: ListItem, container: BlockContainer) {
        containers.append(container)
        visitChildren(of: item)
        containers.removeLast()
    }

    private mutating func visitInlines(of markup: any Markup) {
        visitInlineChildren(of: markup, style: .plain)
        flushParagraph()
    }

    private mutating func flushParagraph() {
        paragraphs.append(Paragraph(containers: containers, inlines: inlines))
        inlines = []
    }

    // MARK: - Inline content

    private mutating func visitInlineChildren(of markup: any Markup, style: TextStyle) {
        for child in markup.children {
            visitInline(child, style: style)
        }
    }

    private mutating func visitInline(_ markup: any Markup, style: TextStyle) {
        var style = style
        switch markup {
        case let text as Markdown.Text:
            appendText(text.string, style: style)
        case is Emphasis:
            style.formats.insert(.italic)
            visitInlineChildren(of: markup, style: style)
        case is Strong:
            style.formats.insert(.bold)
            visitInlineChildren(of: markup, style: style)
        case is Strikethrough:
            style.formats.insert(.strikethrough)
            visitInlineChildren(of: markup, style: style)
        case let code as InlineCode:
            style.formats.insert(.inlineCode)
            appendText(code.code, style: style)
        case let link as Markdown.Link:
            style.link = link.destination
            visitInlineChildren(of: link, style: style)
        case let symbol as SymbolLink:
            appendText(symbol.destination ?? "", style: style)
        case is LineBreak:
            inlines.append(.lineBreak)
        case is SoftBreak:
            flushParagraph()
        case let html as InlineHTML:
            switch html.rawHTML.lowercased().filter({ !$0.isWhitespace }) {
            case "<u>", "<ins>": underlineDepth += 1
            case "</u>", "</ins>": underlineDepth = max(0, underlineDepth - 1)
            case "<br>", "<br/>": inlines.append(.lineBreak)
            default: break
            }
        default:
            visitInlineChildren(of: markup, style: style)
        }
    }

    private mutating func appendText(_ string: String, style: TextStyle) {
        var style = style
        if underlineDepth > 0 { style.formats.insert(.underline) }
        inlines.append(contentsOf: Inline.make(from: string, style: style))
    }
}
