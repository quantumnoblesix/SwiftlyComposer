import Markdown

/// Builds paragraphs from Markdown (CommonMark with GitHub extensions).
///
/// Chat-oriented choices:
/// - A single newline (a CommonMark soft break) starts a new paragraph, as
///   typed in a composer; a hard break (`\` or two spaces) is a line break.
/// - Thematic breaks are dropped, and table rows become paragraphs of cells
///   separated by ` | `.
/// - `||text||` is a spoiler, if there is no space just inside the pipes and
///   each side has exactly two.
/// - Inline `<u>`/`<ins>`, `<br>`, `<span data-mx-spoiler>` and
///   `<img data-mx-emoticon>` are understood; HTML blocks go through
///   ``HTMLImporter``.
struct MarkdownImporter {
    private var paragraphs: [Paragraph] = []
    private var containers: [BlockContainer] = []
    private var inlines: [Inline] = []
    private var underlineDepth = 0
    /// The spoiler in effect inside each open `<span>`.
    private var spanSpoilers: [Spoiler?] = []
    private var isInTable = false

    /// Stands for an escaped pipe while parsing: the parser drops the backslash, and
    /// without it `\|\|` can't be told from the `||` of a spoiler.
    private static let escapedPipe = Character(Unicode.Scalar(0xFDD0 as UInt32)!)

    /// Converts Markdown to paragraphs. Never returns an empty array.
    static func paragraphs(from markdown: String) -> [Paragraph] {
        var importer = MarkdownImporter()
        let document = Markdown.Document(parsing: protectingEscapedPipes(in: markdown.normalizingLineEndings()))
        for block in document.children {
            importer.visitBlock(block)
        }
        return importer.paragraphs.isEmpty ? [Paragraph()] : importer.paragraphs
    }

    private static func protectingEscapedPipes(in markdown: String) -> String {
        guard markdown.contains("\\|") || markdown.contains(escapedPipe) else { return markdown }
        var result = ""
        var isEscaped = false
        for character in markdown where character != escapedPipe {
            if isEscaped, character == "|" {
                result.removeLast()
                result.append(escapedPipe)
            } else {
                result.append(character)
            }
            isEscaped = character == "\\" && !isEscaped
        }
        return result
    }

    /// Puts escaped pipes back: as `|`, or as written where Markdown has no escapes (code and HTML).
    private static func restoringPipes(in string: String, asWritten: Bool = false) -> String {
        string.replacing(String(escapedPipe), with: asWritten ? "\\|" : "|")
    }

    // MARK: - Blocks

    private mutating func visitBlock(_ markup: any Markup) {
        switch markup {
        case let paragraph as Markdown.Paragraph:
            visitInlines(of: paragraph)
        case let heading as Heading:
            visitInlines(of: heading, headingLevel: heading.level)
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
            var text = Self.restoringPipes(in: code.code, asWritten: true)
            if text.hasSuffix("\n") { text.removeLast() }
            let language = code.language?.split(whereSeparator: \.isWhitespace).first
                .flatMap { BlockContainer.usableCodeLanguage(Self.restoringPipes(in: String($0))) }
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                paragraphs.append(Paragraph(containers: containers + [.codeBlock(language: language)], inlines: [.text(String(line), .plain)]))
            }
        case let html as HTMLBlock:
            let imported = HTMLImporter.paragraphs(from: Self.restoringPipes(in: html.rawHTML, asWritten: true))
            guard imported != [Paragraph()] else { return }
            for paragraph in imported {
                paragraphs.append(Paragraph(
                    containers: containers + paragraph.containers,
                    headingLevel: paragraph.headingLevel,
                    inlines: paragraph.inlines
                ))
            }
        case let table as Markdown.Table:
            isInTable = true
            defer { isInTable = false }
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

    private mutating func visitInlines(of markup: any Markup, headingLevel: Int? = nil) {
        visitInlineChildren(of: markup, style: .plain)
        flushParagraph(headingLevel: headingLevel)
        spanSpoilers = []
    }

    private mutating func flushParagraph(headingLevel: Int? = nil) {
        let content = Self.convertingSpoilers(in: inlines.normalized()).map { inline in
            guard case .text(let string, let style) = inline else { return inline }
            return .text(Self.restoringPipes(in: string), style)
        }
        paragraphs.append(Paragraph(containers: containers, headingLevel: headingLevel, inlines: content))
        inlines = []
    }

    // MARK: - Spoilers

    /// Turns `||text||` into spoilers. What is between the pipes may have other formats.
    private static func convertingSpoilers(in inlines: [Inline]) -> [Inline] {
        let pipe = UInt16(UInt8(ascii: "|"))
        let units = Array(inlines.renderedText.utf16)

        /// The offsets of `||` in text, except in code.
        var markers: [Int] = []
        var runStart = 0
        for inline in inlines {
            let runEnd = runStart + inline.length
            if let style = inline.style, !style.formats.contains(.inlineCode) {
                var index = runStart
                while let start = units[index..<runEnd].firstIndex(of: pipe) {
                    let end = units[start..<runEnd].firstIndex { $0 != pipe } ?? runEnd
                    if end - start == 2 { markers.append(start) }
                    index = end
                }
            }
            runStart = runEnd
        }
        guard markers.count > 1 else { return inlines }

        func hasContent(at index: Int) -> Bool {
            guard units.indices.contains(index) else { return false }
            return Unicode.Scalar(units[index])?.properties.isWhitespace != true
        }

        var spoilers: [(opener: Int, closer: Int)] = []
        var opener: Int?
        for marker in markers {
            if let start = opener, hasContent(at: marker - 1) {
                spoilers.append((start, marker))
                opener = nil
            } else if hasContent(at: marker + 2) {
                opener = opener ?? marker
            }
        }

        var result = inlines
        for (opener, closer) in spoilers.reversed() {
            result = result
                .mappingStyles(from: opener + 2, to: closer) { $0.spoiler = $0.spoiler ?? Spoiler() }
                .replacing(from: closer, to: closer + 2, with: [])
                .replacing(from: opener, to: opener + 2, with: [])
        }
        return result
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
            // The table syntax itself unescapes pipes, even in code.
            appendText(Self.restoringPipes(in: code.code, asWritten: !isInTable), style: style)
        case let link as Markdown.Link:
            style.link = link.destination.map { Self.restoringPipes(in: $0) }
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
            default: visitInlineTag(Self.restoringPipes(in: html.rawHTML, asWritten: true))
            }
        default:
            visitInlineChildren(of: markup, style: style)
        }
    }

    /// Reads the tags of spoilers and custom emoji.
    private mutating func visitInlineTag(_ html: String) {
        let spoiler = spanSpoilers.last ?? nil
        switch HTMLTokenizer.tokenize(html).first {
        case .startTag("span", let attributes, _):
            spanSpoilers.append(HTMLImporter.spoiler(attributes: attributes, in: spoiler))
        case .endTag("span"):
            _ = spanSpoilers.popLast()
        case .startTag("img", let attributes, _):
            if let inline = HTMLImporter.customEmoji(attributes: attributes, spoiler: spoiler) { inlines.append(inline) }
        default:
            break
        }
    }

    private mutating func appendText(_ string: String, style: TextStyle) {
        var style = style
        if underlineDepth > 0 { style.formats.insert(.underline) }
        if let spoiler = spanSpoilers.last ?? nil { style.spoiler = spoiler }
        inlines.append(contentsOf: Inline.make(from: string, style: style))
    }
}
