extension ComposerModel {
    /// Inserts rich content, such as pasted HTML, in place of the selection.
    ///
    /// The first pasted paragraph joins the paragraph at the cursor and the
    /// text after the cursor joins the last pasted paragraph. Pasted
    /// paragraphs without blocks of their own take the blocks of the paragraph
    /// at the cursor (pasting lines into a list adds items). A pasted heading that
    /// joins a paragraph with text becomes part of that text. In a code block,
    /// the content's plain text is inserted.
    ///
    /// Content that does not fit in ``characterLimit`` is cut at the end, before
    /// a mention or custom emoji that would not fit whole.
    @discardableResult
    public mutating func insert(_ fragment: Document) -> ComposerUpdate {
        guard !fragment.isEmpty || fragment.paragraphs.count > 1 else { return makeUpdate(.keep) }
        let startLocation = document.location(of: selection.start)
        let isInCodeBlock = document.paragraphs[startLocation.paragraph].isCodeBlock

        var fragment = fragment
        if let room = characterRoom(replacing: selection) {
            // A pasted block starts on a new line when there is text before the cursor.
            let addsParagraphBreak = !isInCodeBlock && startLocation.offset > 0
                && !fragment.paragraphs[0].containers.isEmpty
            fragment = fragment.prefix(max(0, addsParagraphBreak ? room - 1 : room))
            if fragment.isEmpty, fragment.paragraphs.count == 1 {
                return replaceText("")
            }
        }

        if isInCodeBlock {
            return replaceText(fragment.plainText)
        }
        if fragment.paragraphs.count == 1, fragment.paragraphs[0].containers.isEmpty, fragment.paragraphs[0].headingLevel == nil {
            return replace(selection, with: fragment.paragraphs[0].inlines)
        }

        history.willEdit(.other, from: snapshot)
        removeText(in: selection)
        let location = document.location(of: selection.start)
        let current = document.paragraphs[location.paragraph]
        let (head, tail) = current.inlines.split(at: location.offset)

        var pasted = fragment.paragraphs[...]
        var result: [Paragraph] = []
        if let first = pasted.first, first.containers.isEmpty {
            let becomesHeading = head.isEmpty && (tail.isEmpty || pasted.count > 1)
            result.append(Paragraph(
                containers: current.containers,
                headingLevel: becomesHeading ? first.headingLevel ?? current.headingLevel : current.headingLevel,
                inlines: head + first.inlines
            ))
            pasted = pasted.dropFirst()
        } else if !head.isEmpty || pasted.isEmpty {
            result.append(Paragraph(containers: current.containers, headingLevel: current.headingLevel, inlines: head))
        }
        for paragraph in pasted {
            result.append(paragraph.containers.isEmpty
                ? Paragraph(containers: current.containers, headingLevel: paragraph.headingLevel, inlines: paragraph.inlines)
                : paragraph)
        }

        let pastedLength = result.reduce(0) { $0 + $1.length } + result.count - 1
        result[result.count - 1].inlines = (result[result.count - 1].inlines + tail).normalized()
        let start = document.startOffset(ofParagraph: location.paragraph)
        document.paragraphs.replaceSubrange(location.paragraph...location.paragraph, with: result)
        normalizeCodeBlocks()

        selection = .cursor(start + pastedLength)
        pendingFormats = [:]
        history.didEdit(.other, cursor: selection.start)
        return makeUpdate(.replaceAll(document, selection: selection))
    }
}

extension Document {
    /// The start of the document, up to `count` characters of ``plainText``.
    /// Ends before a mention or custom emoji that does not fit whole.
    func prefix(_ count: Int) -> Document {
        let text = plainText
        let kept = text.prefix(count)
        guard kept.endIndex < text.endIndex else { return self }

        // What is left to take, in UTF-16 code units of the plain text.
        var remaining = kept.utf16.count
        var result: [Paragraph] = []
        for paragraph in paragraphs {
            if !result.isEmpty {
                guard remaining > 0 else { break }
                remaining -= 1
            }
            var inlines: [Inline] = []
            for inline in paragraph.inlines {
                let length = inline.plainText.utf16.count
                guard length <= remaining else {
                    if case .text(let string, let style) = inline {
                        inlines.append(.text(string.split(atUTF16Offset: remaining).0, style))
                    }
                    result.append(Paragraph(containers: paragraph.containers, headingLevel: paragraph.headingLevel, inlines: inlines))
                    return Document(paragraphs: result)
                }
                inlines.append(inline)
                remaining -= length
            }
            result.append(Paragraph(containers: paragraph.containers, headingLevel: paragraph.headingLevel, inlines: inlines))
        }
        return Document(paragraphs: result)
    }

    /// The part of the document inside `range`, e.g. to copy a selection.
    /// A slice of a single paragraph keeps only its inline content, so
    /// pasting it does not bring the paragraph's blocks or heading along.
    public func slice(_ range: TextRange) -> Document {
        let range = range.clamped(to: length)
        let first = location(of: range.start)
        let last = location(of: range.end)
        if first.paragraph == last.paragraph {
            let inlines = paragraphs[first.paragraph].inlines.slice(from: first.offset, to: last.offset)
            return Document(paragraphs: [Paragraph(inlines: inlines)])
        }
        return Document(paragraphs: (first.paragraph...last.paragraph).map { index in
            let paragraph = paragraphs[index]
            let start = index == first.paragraph ? first.offset : 0
            let end = index == last.paragraph ? last.offset : paragraph.length
            return Paragraph(
                containers: paragraph.containers,
                headingLevel: paragraph.headingLevel,
                inlines: paragraph.inlines.slice(from: start, to: end)
            )
        })
    }
}
