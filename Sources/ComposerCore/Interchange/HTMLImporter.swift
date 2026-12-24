/// Builds paragraphs from an HTML fragment.
///
/// Supported: `p`, `div`, `h1` to `h6`, `br`, `blockquote`,
/// `ul`/`ol` (with `start`)/`li`, `pre` (with or without `code`, and with a
/// `language-…` class on either), `b`/`strong`,
/// `i`/`em`, `u`/`ins`, `s`/`del`/`strike`, `code`, `a[href]`, mentions
/// written as `a[data-mention-type]`, spoilers written as `span[data-mx-spoiler]`,
/// and custom emoji written as `img[data-mx-emoticon]`. Other images are dropped
/// and other elements are transparent;
/// `script`, `style`, `head` and Matrix reply fallbacks (`mx-reply`) are skipped.
///
/// Whitespace that contains a newline (source formatting) collapses to one
/// space and is dropped at paragraph edges; runs of spaces are kept as typed.
struct HTMLImporter {
    private enum FrameKind {
        case paragraph(emittedBefore: Int)
        case quote(emittedBefore: Int)
        case list
        case listItem(emittedBefore: Int)
        case preformatted
        case inline
        case mention
        case skipped
        case transparent
    }

    private struct Frame {
        let name: String
        let kind: FrameKind
    }

    private struct PendingMention {
        var kind: Mention.Kind
        var url: String?
        var spoiler: Spoiler?
        var text = ""
    }

    private var paragraphs: [Paragraph] = []
    private var containers: [BlockContainer] = []
    /// The level of the heading that is open, if any.
    private var headingLevel: Int?
    private var inlines: [Inline] = []
    private var endsWithCollapsedSpace = false
    private var styles: [TextStyle] = [.plain]
    private var lists: [(ListStyle, Int)] = []
    private var frames: [Frame] = []
    private var preformattedText: String?
    /// The languages named by the open `pre` and by the first `code` in it.
    private var preLanguage: String?
    private var codeLanguage: String?
    private var mention: PendingMention?
    private var skippedDepth = 0

    private static let voidElements: Set = ["br", "hr", "img", "input", "meta", "link", "wbr", "area", "base", "col", "embed", "source", "track"]
    private static let headingElements = ["h1", "h2", "h3", "h4", "h5", "h6"]
    private static let paragraphElements: Set = Set(["p", "div", "section", "article", "header", "footer", "figure", "details", "summary", "dd", "dt"] + headingElements)
    private static let skippedElements: Set = ["script", "style", "head", "title", "mx-reply", "template"]
    private static let blockElements: Set = paragraphElements.union(["blockquote", "ul", "ol", "li", "pre", "table", "tr", "hr"])

    /// Converts an HTML fragment to paragraphs. Never returns an empty array.
    static func paragraphs(from html: String) -> [Paragraph] {
        var importer = HTMLImporter()
        for token in HTMLTokenizer.tokenize(html) {
            importer.consume(token)
        }
        importer.closeFrames(downTo: 0)
        importer.flushInlines()
        return importer.paragraphs.isEmpty ? [Paragraph()] : importer.paragraphs
    }

    // MARK: - Tokens

    private mutating func consume(_ token: HTMLToken) {
        switch token {
        case .startTag(let name, let attributes, let selfClosing):
            startTag(name, attributes: attributes, selfClosing: selfClosing)
        case .endTag(let name):
            if let index = frames.lastIndex(where: { $0.name == name }) {
                closeFrames(downTo: index)
            }
        case .text(let text):
            appendText(text)
        }
    }

    private mutating func startTag(_ name: String, attributes: [String: String], selfClosing: Bool) {
        if skippedDepth > 0 {
            if !Self.voidElements.contains(name), !selfClosing { frames.append(Frame(name: name, kind: .transparent)) }
            return
        }
        if name == "br" {
            if preformattedText != nil {
                preformattedText? += "\n"
            } else if mention == nil {
                appendInline(.lineBreak)
            }
            return
        }
        if name == "img", let inline = Self.customEmoji(attributes: attributes, spoiler: styles.last?.spoiler) {
            if preformattedText != nil {
                preformattedText? += inline.plainText
            } else if mention != nil {
                mention?.text += inline.plainText
            } else {
                appendInline(inline)
            }
            return
        }
        if Self.voidElements.contains(name) { return }
        if preformattedText != nil || mention != nil {
            if name == "code", preformattedText != nil, codeLanguage == nil {
                codeLanguage = Self.language(fromClass: attributes["class"])
            }
            if !selfClosing { frames.append(Frame(name: name, kind: .transparent)) }
            return
        }

        var outerHeadingLevel: Int?
        if Self.blockElements.contains(name) {
            outerHeadingLevel = closeOpenParagraph()
            if name == "li", let index = frames.lastIndex(where: { ["li", "ul", "ol"].contains($0.name) }),
               frames[index].name == "li" {
                closeFrames(downTo: index)
            }
            flushInlines()
        }

        let kind: FrameKind
        switch name {
        case _ where Self.paragraphElements.contains(name):
            kind = .paragraph(emittedBefore: paragraphs.count)
            headingLevel = Self.headingElements.firstIndex(of: name).map { $0 + 1 } ?? outerHeadingLevel
        case "blockquote":
            containers.append(.quote)
            kind = .quote(emittedBefore: paragraphs.count)
        case "ul", "ol":
            let start = attributes["start"].flatMap { Int($0.trimmingWhitespace()) } ?? 1
            lists.append(name == "ol" ? (.ordered, start) : (.unordered, 1))
            kind = .list
        case "li":
            let (style, start) = lists.last ?? (.unordered, 1)
            containers.append(.list(style, start: start))
            kind = .listItem(emittedBefore: paragraphs.count)
        case "pre":
            preformattedText = ""
            preLanguage = Self.language(fromClass: attributes["class"])
            codeLanguage = nil
            kind = .preformatted
        case "a" where attributes["data-mention-type"] != nil:
            let type = attributes["data-mention-type"]
            let mentionKind: Mention.Kind = type == "room" ? .room : type == "at-room" ? .atRoom : .user
            let href = attributes["href"]
            mention = PendingMention(kind: mentionKind, url: mentionKind == .atRoom || href == "#" ? nil : href, spoiler: styles.last?.spoiler)
            kind = .mention
        case _ where Self.skippedElements.contains(name):
            skippedDepth += 1
            kind = .skipped
        default:
            if let style = style(for: name, attributes: attributes) {
                styles.append(style)
                kind = .inline
            } else {
                kind = .transparent
            }
        }
        if selfClosing {
            close(Frame(name: name, kind: kind))
        } else {
            frames.append(Frame(name: name, kind: kind))
        }
    }

    /// The language in a class list such as `hljs language-swift`.
    private static func language(fromClass classes: String?) -> String? {
        let prefix = "language-"
        return classes?.split(whereSeparator: \.isWhitespace).lazy
            .filter { $0.hasPrefix(prefix) }
            .compactMap { BlockContainer.usableCodeLanguage($0.dropFirst(prefix.count)) }
            .first
    }

    /// The custom emoji an `img` stands for, or its text if it has no image. `nil` for other images.
    static func customEmoji(attributes: [String: String], spoiler: Spoiler?) -> Inline? {
        guard attributes["data-mx-emoticon"] != nil else { return nil }
        func text(_ name: String) -> String? {
            attributes[name].map { $0.singleLine() }.flatMap { $0.isEmpty ? nil : $0 }
        }
        let title = text("title")
        guard let name = text("alt") ?? title else {
            return attributes["src"].map { .customEmoji(CustomEmoji(shortcode: "", url: $0, spoiler: spoiler)) }
        }
        guard let url = attributes["src"], !url.isEmpty else {
            return .text(name, TextStyle(formats: spoiler == nil ? [] : [.spoiler], spoilerReason: spoiler?.reason))
        }
        var emoji = CustomEmoji(shortcode: name, url: url, spoiler: spoiler)
        // The exporter repeats the shortcode for an emoji without a title.
        if title != emoji.plainText { emoji.title = title }
        return .customEmoji(emoji)
    }

    /// The spoiler a `span` starts inside `outer`, which it may continue.
    static func spoiler(attributes: [String: String], in outer: Spoiler?) -> Spoiler? {
        guard let reason = attributes["data-mx-spoiler"] else { return outer }
        let spoiler = Spoiler(reason: reason)
        return spoiler.reason == nil ? outer ?? spoiler : spoiler
    }

    private func style(for name: String, attributes: [String: String]) -> TextStyle? {
        var style = styles.last ?? .plain
        switch name {
        case "b", "strong": style.formats.insert(.bold)
        case "i", "em", "cite", "var": style.formats.insert(.italic)
        case "u", "ins": style.formats.insert(.underline)
        case "s", "del", "strike": style.formats.insert(.strikethrough)
        case "code", "tt", "kbd", "samp": style.formats.insert(.inlineCode)
        case "span": style.spoiler = Self.spoiler(attributes: attributes, in: style.spoiler)
        case "a":
            guard let href = attributes["href"], !href.isEmpty else { return nil }
            style.link = href
        default: return nil
        }
        return style
    }

    // MARK: - Frames

    private mutating func closeFrames(downTo index: Int) {
        while frames.count > index {
            close(frames.removeLast())
        }
    }

    /// Closes an open `p`, `div` or similar when a block starts inside it. If it has no
    /// content of its own, it only wraps the block and adds no empty paragraph; the
    /// level of such a heading is returned, for the block to take.
    private mutating func closeOpenParagraph() -> Int? {
        guard let index = frames.lastIndex(where: {
            if case .paragraph = $0.kind { true } else { false }
        }), case .paragraph(let emittedBefore) = frames[index].kind else { return nil }
        let hasBlockAbove = frames[(index + 1)...].contains { frame in
            switch frame.kind {
            case .quote, .list, .listItem, .preformatted: true
            default: false
            }
        }
        guard !hasBlockAbove else { return nil }
        closeFrames(downTo: index + 1)
        frames.removeLast()
        flushInlines()
        defer { headingLevel = nil }
        return paragraphs.count == emittedBefore ? headingLevel : nil
    }

    private mutating func close(_ frame: Frame) {
        switch frame.kind {
        case .paragraph(let emittedBefore):
            flushInlines()
            if paragraphs.count == emittedBefore { paragraphs.append(Paragraph(containers: containers, headingLevel: headingLevel)) }
            headingLevel = nil
        case .quote(let emittedBefore):
            flushInlines()
            if paragraphs.count == emittedBefore { paragraphs.append(Paragraph(containers: containers)) }
            containers.removeLast()
        case .list:
            flushInlines()
            lists.removeLast()
        case .listItem(let emittedBefore):
            flushInlines()
            if paragraphs.count == emittedBefore { paragraphs.append(Paragraph(containers: containers)) }
            containers.removeLast()
        case .preformatted:
            var text = preformattedText ?? ""
            preformattedText = nil
            if text.hasSuffix("\n") { text.removeLast() }
            let codeBlock = BlockContainer.codeBlock(language: codeLanguage ?? preLanguage)
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                paragraphs.append(Paragraph(containers: containers + [codeBlock], inlines: [.text(String(line), .plain)]))
            }
        case .inline:
            styles.removeLast()
        case .mention:
            if let pending = mention {
                mention = nil
                let text = pending.text.trimmingWhitespace()
                appendInline(.mention(Mention(
                    kind: pending.kind,
                    url: pending.url,
                    displayText: text.isEmpty && pending.kind == .atRoom ? "@room" : text,
                    spoiler: pending.spoiler
                )))
            }
        case .skipped:
            skippedDepth -= 1
        case .transparent:
            break
        }
    }

    // MARK: - Content

    private mutating func appendText(_ text: String) {
        guard skippedDepth == 0 else { return }
        let text = text.removingAttachmentCharacters()
        if let preformatted = preformattedText {
            // Like in a browser, a newline right after `<pre>` is not content.
            let followsPre = preformatted.isEmpty && frames.last?.name == "pre"
            preformattedText = preformatted + (followsPre && text.hasPrefix("\n") ? String(text.dropFirst()) : text)
            return
        }
        if mention != nil {
            mention?.text += text
            return
        }

        // Collapse source-formatting whitespace (runs that contain a line break or tab).
        var collapsed = ""
        var run = ""
        func endRun() {
            if run.contains(where: { $0 == "\n" || $0 == "\t" }) { collapsed += " " } else { collapsed += run }
            run = ""
        }
        for character in text {
            if character == " " || character == "\n" || character == "\t" {
                run.append(character)
            } else {
                endRun()
                collapsed.append(character)
            }
        }
        let trailingRunCollapses = run.contains(where: { $0 == "\n" || $0 == "\t" })
        endRun()

        if inlines.isEmpty {
            if collapsed.allSatisfy({ $0 == " " }) { return }
            let leadingRun = text.prefix { $0 == " " || $0 == "\n" || $0 == "\t" }
            if leadingRun.contains(where: { $0 == "\n" || $0 == "\t" }) { collapsed.removeFirst() }
        }
        guard !collapsed.isEmpty else { return }
        inlines.append(contentsOf: Inline.make(from: collapsed, style: styles.last ?? .plain))
        endsWithCollapsedSpace = trailingRunCollapses
    }

    private mutating func appendInline(_ inline: Inline) {
        inlines.append(inline)
        endsWithCollapsedSpace = false
    }

    private mutating func flushInlines() {
        guard !inlines.isEmpty else { return }
        if endsWithCollapsedSpace, case .text(let string, let style)? = inlines.last, string.hasSuffix(" ") {
            inlines[inlines.count - 1] = .text(String(string.dropLast()), style)
        }
        paragraphs.append(Paragraph(containers: containers, headingLevel: headingLevel, inlines: inlines))
        inlines = []
        endsWithCollapsedSpace = false
    }
}

extension StringProtocol {
    func trimmingWhitespace() -> String {
        String(drop { $0.isWhitespace }.reversed().drop { $0.isWhitespace }.reversed())
    }
}
