#if canImport(UIKit)
import UIKit

/// The composer's content when Writing Tools started changing the text view, and how to
/// read its result back.
@MainActor
struct WritingToolsSession {
    /// Whether the session edits Markdown source, which needs no reading back.
    let isPlainText: Bool
    private let document: Document
    private let style: ComposerStyle
    /// The mentions (and anything else drawn in place of one character) by their attachment.
    private let objects: [ObjectIdentifier: Inline]
    /// The content as read back from the text view before any change. What reading loses
    /// (e.g. bold in a bold font) is lost here too, so it doesn't look like a change.
    private let originalLines: [[Inline]]
    /// Keeps the pills alive, so that no other object takes their identity.
    private let originalText: NSAttributedString

    /// - Parameters:
    ///   - document: The content, which `text` shows as rendered.
    init(isPlainText: Bool, document: Document, text: NSAttributedString, style: ComposerStyle) {
        self.isPlainText = isPlainText
        self.document = document
        self.style = style
        originalText = NSAttributedString(attributedString: text)
        objects = isPlainText ? [:] : Self.objects(in: originalText, document: document)
        originalLines = isPlainText ? [] : Self.lines(of: originalText, document: document, style: style, objects: objects)
    }

    // MARK: - Reading the result

    /// The document `text` now stands for, or `nil` if nothing changed, e.g. because the
    /// result was discarded.
    ///
    /// Inline formatting is read from the text's attributes. Blocks aren't in the text, so
    /// each line keeps those of the line it came from.
    func document(from text: NSAttributedString) -> Document? {
        let lines = Self.lines(of: text, document: document, style: style, objects: objects)
        let origins = Self.origins(of: lines.map(\.renderedLine), in: originalLines.map(\.renderedLine))
        let paragraphs = zip(lines, origins).enumerated().map { index, line in
            let (inlines, origin) = line
            guard let origin else {
                return Paragraph(containers: containersAround(index, origins: origins), inlines: inlines)
            }
            let original = document.paragraphs[origin]
            if inlines == originalLines[origin] { return original }
            if original.isCodeBlock {
                return Paragraph(containers: original.containers, inlines: [.text(inlines.map(\.plainText).joined(), .plain)])
            }
            // Heading fonts are bold themselves, so bold can't be told apart in them.
            return Paragraph(
                containers: original.containers,
                headingLevel: original.headingLevel,
                inlines: original.headingLevel == nil ? inlines : inlines.removingBold()
            )
        }
        let result = Document(paragraphs: paragraphs)
        return result == document ? nil : result
    }

    /// The blocks of a new line: those of the lines around it, if they agree.
    private func containersAround(_ index: Int, origins: [Int?]) -> [BlockContainer] {
        guard let before = origins[..<index].last(where: { $0 != nil }) ?? nil,
              let after = origins[(index + 1)...].first(where: { $0 != nil }) ?? nil
        else { return [] }
        let paragraph = document.paragraphs[before]
        return !paragraph.isCodeBlock && paragraph.containers == document.paragraphs[after].containers ? paragraph.containers : []
    }

    /// Which old line each new line came from. Unchanged lines match each other; between
    /// them, changed lines are paired in order, and extra ones share the last old line.
    /// `nil` for lines that were added where nothing was removed.
    static func origins(of new: [String], in old: [String]) -> [Int?] {
        var removed: Set<Int> = []
        var inserted: Set<Int> = []
        for change in new.difference(from: old) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var result: [Int?] = []
        var oldIndex = 0
        while result.count < new.count {
            let gapStart = oldIndex
            while removed.contains(oldIndex) { oldIndex += 1 }
            var position = gapStart
            while inserted.contains(result.count) {
                result.append(gapStart == oldIndex ? nil : min(position, oldIndex - 1))
                position += 1
            }
            if result.count < new.count {
                result.append(oldIndex)
                oldIndex += 1
            }
        }
        return result
    }

    /// The inlines drawn in place of one character, in order.
    private static func objects(in document: Document) -> [Inline] {
        document.paragraphs.flatMap(\.inlines).filter { inline in
            switch inline {
            case .text, .lineBreak: false
            default: true
            }
        }
    }

    /// Pairs the attachments in `text` with the inlines of `document` they were rendered from.
    private static func objects(in text: NSAttributedString, document: Document) -> [ObjectIdentifier: Inline] {
        var inlines = objects(in: document)[...]
        var result: [ObjectIdentifier: Inline] = [:]
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let value = value as? NSTextAttachment else { return }
            // Neighbours that are the same mention share one attachment.
            for _ in 0..<range.length {
                if let inline = inlines.popFirst() { result[ObjectIdentifier(value)] = inline }
            }
        }
        return result
    }

    /// Reads the inline content of each line.
    private static func lines(
        of text: NSAttributedString, document: Document, style: ComposerStyle, objects: [ObjectIdentifier: Inline]
    ) -> [[Inline]] {
        // A mention whose pill came back as another object is recognised by its order.
        var unclaimed = Self.objects(in: document)
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let value = value as? NSTextAttachment, let object = objects[ObjectIdentifier(value)] else { return }
            for _ in 0..<range.length {
                if let index = unclaimed.firstIndex(of: object) { unclaimed.remove(at: index) }
            }
        }
        // `URL` may spell a link differently from the document.
        var links: [String: String] = [:]
        for case .text(_, let textStyle) in document.paragraphs.flatMap(\.inlines) {
            if let link = textStyle.link { links[URL(string: link)?.absoluteString ?? link] = link }
        }

        var lines: [[Inline]] = [[]]
        var followsReturn = false
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            let textStyle = Self.textStyle(of: attributes, style: style, links: links)
            var run = String.UnicodeScalarView()
            func endRun() {
                if !run.isEmpty { lines[lines.count - 1].append(.text(String(run), textStyle)) }
                run = String.UnicodeScalarView()
            }
            for scalar in (text.string as NSString).substring(with: range).unicodeScalars {
                defer { followsReturn = scalar == "\r" }
                switch scalar {
                case "\n" where followsReturn:
                    break
                case "\n", "\r", "\u{2029}":
                    endRun()
                    lines.append([])
                case "\u{2028}":
                    endRun()
                    lines[lines.count - 1].append(.lineBreak)
                case InsertedImages.placeholder:
                    endRun()
                    let attachment = attributes[.attachment] as? NSTextAttachment
                    if let object = attachment.flatMap({ objects[ObjectIdentifier($0)] }) {
                        lines[lines.count - 1].append(object)
                    } else if attributes[.adaptiveImageGlyph] == nil, !unclaimed.isEmpty {
                        lines[lines.count - 1].append(unclaimed.removeFirst())
                    }
                default:
                    run.append(scalar)
                }
            }
            endRun()
        }
        return lines.map { Paragraph(inlines: $0).inlines }
    }

    /// The formatting that attributes stand for: the reverse of ``ComposerRenderer``.
    private static func textStyle(of attributes: [NSAttributedString.Key: Any], style: ComposerStyle, links: [String: String]) -> TextStyle {
        var result = TextStyle()
        if let link = (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String {
            result.link = links[link] ?? link
        }
        if let reason = attributes[.composerSpoiler] as? String { result.spoiler = Spoiler(reason: reason) }
        if isCode(attributes, style: style) {
            result.formats.insert(.inlineCode)
            return result
        }
        let intent = (attributes[.inlinePresentationIntent] as? NSNumber)
            .map { InlinePresentationIntent(rawValue: $0.uintValue) } ?? []
        let traits = (attributes[.font] as? UIFont)?.fontDescriptor.symbolicTraits
            .subtracting(style.font.fontDescriptor.symbolicTraits) ?? []
        if traits.contains(.traitBold) || intent.contains(.stronglyEmphasized) { result.formats.insert(.bold) }
        if traits.contains(.traitItalic) || intent.contains(.emphasized) { result.formats.insert(.italic) }
        if (attributes[.underlineStyle] as? Int ?? 0) != 0 { result.formats.insert(.underline) }
        if (attributes[.strikethroughStyle] as? Int ?? 0) != 0 || intent.contains(.strikethrough) {
            result.formats.insert(.strikethrough)
        }
        return result
    }

    private static func isCode(_ attributes: [NSAttributedString.Key: Any], style: ComposerStyle) -> Bool {
        if let intent = attributes[.inlinePresentationIntent] as? NSNumber,
           InlinePresentationIntent(rawValue: intent.uintValue).contains(.code) { return true }
        if let background = attributes[.backgroundColor] as? UIColor, background == style.inlineCodeBackground { return true }
        guard let font = attributes[.font] as? UIFont else { return false }
        return font.fontDescriptor.symbolicTraits.contains(.traitMonoSpace)
            && !style.font.fontDescriptor.symbolicTraits.contains(.traitMonoSpace)
    }

    // MARK: - Protected text

    /// The parts of `range` that Writing Tools must leave alone: mentions, code, links,
    /// web addresses and spoilers, whose text a rewrite could reveal. The ranges count from the start of `range`, as UIKit expects.
    ///
    /// - Parameter document: The content, if `text` still shows it unchanged.
    static func protectedRanges(
        in range: NSRange, of text: NSAttributedString, document: Document?, isPlainText: Bool, style: ComposerStyle
    ) -> [NSRange] {
        let range = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        guard range.length > 0 else { return [] }
        var protected = IndexSet()
        func protect(_ range: NSRange) {
            if let range = Range(range), !range.isEmpty { protected.insert(integersIn: range) }
        }

        let pattern = isPlainText ? markdownPattern : addressPattern
        for match in pattern.matches(in: text.string, range: NSRange(location: 0, length: text.length)) {
            protect(match.range)
        }
        if !isPlainText {
            text.enumerateAttributes(in: range) { attributes, range, _ in
                if attributes[.attachment] != nil || attributes[.link] != nil || attributes[.composerSpoiler] != nil
                    || isCode(attributes, style: style) { protect(range) }
            }
            // Attributes don't tell code apart when all text is monospaced.
            var start = 0
            for paragraph in document?.paragraphs ?? [] {
                var position = start
                for inline in paragraph.inlines {
                    if paragraph.isCodeBlock { protect(NSRange(location: position, length: inline.length)) }
                    if case .text(_, let textStyle) = inline, textStyle.formats.contains(.inlineCode) {
                        protect(NSRange(location: position, length: inline.length))
                    }
                    position += inline.length
                }
                start = position + 1
            }
        }
        guard let bounds = Range(range) else { return [] }
        return protected.intersection(IndexSet(integersIn: bounds)).rangeView.map {
            NSRange(location: $0.lowerBound - range.location, length: $0.count)
        }
    }

    private static let addressPattern = try! NSRegularExpression(pattern: #"https?://[^\s)>\]]+"#)
    /// Code blocks, inline code, links (which mentions are too), addresses, spoilers and HTML tags in Markdown source.
    private static let markdownPattern = try! NSRegularExpression(
        pattern: #"```[\s\S]*?(?:```|\z)|`[^`\n]+`|\[[^\]\n]*\]\([^)\n]*\)|https?://[^\s)>\]]+|\|\|[^\n]+?\|\||<span data-mx-spoiler[^>]*>[\s\S]*?</span>|<[^>\n]+>"#
    )
}

private extension [Inline] {
    func removingBold() -> [Inline] {
        map { inline in
            guard case .text(let string, var style) = inline else { return inline }
            style.formats.remove(.bold)
            return .text(string, style)
        }
    }

    var renderedLine: String { map(\.renderedText).joined() }
}
#endif
