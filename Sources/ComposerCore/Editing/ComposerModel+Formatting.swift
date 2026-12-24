extension ComposerModel {
    // MARK: - Action states

    /// The state of every action at the current selection.
    public var actionStates: [ComposerAction: ActionState] {
        Dictionary(uniqueKeysWithValues: ComposerAction.allCases.map { ($0, actionState(for: $0)) })
    }

    /// The state of one action at the current selection.
    ///
    /// Inline formats are disabled in code blocks, and inline code disables the
    /// other inline formats. Lists, quotes and headings are disabled when the selection
    /// touches a code block. Indent needs list items that follow an item at
    /// the same level; unindent needs nested list items.
    public func actionState(for action: ComposerAction) -> ActionState {
        let paragraphs = selectedParagraphs.map { document.paragraphs[$0] }

        if let format = action.inlineFormat {
            if paragraphs.allSatisfy(\.isCodeBlock) { return .disabled }
            let active = activeFormats
            if format != .inlineCode, active.contains(.inlineCode) { return .disabled }
            return active.contains(format) ? .reversed : .enabled
        }

        let touchesCode = paragraphs.contains(where: \.isCodeBlock)
        if let level = action.headingLevel {
            if touchesCode { return .disabled }
            return paragraphs.allSatisfy { $0.headingLevel == level } ? .reversed : .enabled
        }
        switch action {
        case .orderedList, .unorderedList:
            if touchesCode { return .disabled }
            let style: ListStyle = action == .orderedList ? .ordered : .unordered
            return paragraphs.allSatisfy { $0.listStyle == style } ? .reversed : .enabled
        case .quote:
            if touchesCode { return .disabled }
            return paragraphs.allSatisfy { $0.containers.contains(.quote) } ? .reversed : .enabled
        case .codeBlock:
            return paragraphs.allSatisfy(\.isCodeBlock) ? .reversed : .enabled
        case .link:
            switch linkAction {
            case .disabled: return .disabled
            case .edit: return .reversed
            case .create, .createWithText: return .enabled
            }
        case .indent:
            return canIndent ? .enabled : .disabled
        case .unindent:
            return canUnindent ? .enabled : .disabled
        case .undo:
            return history.canUndo ? .enabled : .disabled
        case .redo:
            return history.canRedo ? .enabled : .disabled
        case .bold, .italic, .underline, .strikethrough, .inlineCode, .spoiler,
             .heading1, .heading2, .heading3, .heading4, .heading5, .heading6:
            return .disabled
        }
    }

    /// The inline formats active at the selection: at a cursor, the formats the
    /// next typed text gets; for a range, the formats all of its text shares. A
    /// spoiler must cover the range's mentions and custom emoji too.
    var activeFormats: Set<InlineFormat> {
        guard !selection.isEmpty else { return insertionStyle(for: selection).formats }
        var common: Set<InlineFormat>?
        var hasVisibleAtom = false
        var hasHiddenAtom = false
        for inline in formattedInlines(in: selection) {
            if let style = inline.style {
                common = common.map { $0.intersection(style.formats) } ?? style.formats
            } else if inline.isAtom {
                if inline.spoiler == nil { hasVisibleAtom = true } else { hasHiddenAtom = true }
            }
        }
        var active = common ?? (hasHiddenAtom ? [.spoiler] : [])
        if hasVisibleAtom { active.remove(.spoiler) }
        return active
    }

    // MARK: - Inline formats

    mutating func toggle(_ format: InlineFormat) -> ComposerUpdate {
        let isActive = activeFormats.contains(format)

        if selection.isEmpty {
            pendingFormats[format] = !isActive
            if format == .inlineCode, !isActive {
                for other in InlineFormat.allCases where other != .inlineCode {
                    pendingFormats[other] = false
                }
            }
            return makeUpdate(.keep)
        }

        let range = selection
        // Content added to a spoiler takes its reason, so the selection becomes one spoiler.
        let spoiler = format == .spoiler ? formattedInlines(in: range).lazy.compactMap(\.spoiler).first : nil
        return editBlocks { document in
            document.mapTextStyles(in: range) { style in
                if isActive {
                    style.formats.remove(format)
                } else if format == .inlineCode {
                    style.formats = [.inlineCode]
                } else if format == .spoiler {
                    style.spoiler = style.spoiler ?? spoiler ?? Spoiler()
                } else {
                    style.formats.insert(format)
                }
            }
        }
    }

    /// The content of `range` that can be formatted, which leaves out code blocks.
    private func formattedInlines(in range: TextRange) -> [Inline] {
        let first = document.location(of: range.start)
        let last = document.location(of: range.end)
        return (first.paragraph...last.paragraph).flatMap { index -> [Inline] in
            let paragraph = document.paragraphs[index]
            guard !paragraph.isCodeBlock else { return [] }
            let start = index == first.paragraph ? first.offset : 0
            let end = index == last.paragraph ? last.offset : paragraph.length
            return paragraph.inlines.slice(from: start, to: end)
        }
    }

    // MARK: - Blocks

    mutating func toggleList(_ style: ListStyle) -> ComposerUpdate {
        let indices = selectedParagraphs
        let isActive = indices.allSatisfy { document.paragraphs[$0].listStyle == style }
        return editBlocks { document in
            for index in indices {
                if isActive {
                    document.paragraphs[index].containers.removeLast()
                } else if document.paragraphs[index].listStyle != nil {
                    document.paragraphs[index].containers[document.paragraphs[index].containers.count - 1] = .list(style)
                } else {
                    document.paragraphs[index].containers.append(.list(style))
                }
            }
        }
    }

    mutating func toggleQuote() -> ComposerUpdate {
        let indices = selectedParagraphs
        let isActive = indices.allSatisfy { document.paragraphs[$0].containers.contains(.quote) }
        return editBlocks { document in
            for index in indices {
                if isActive {
                    if let quote = document.paragraphs[index].containers.lastIndex(of: .quote) {
                        document.paragraphs[index].containers.remove(at: quote)
                    }
                } else if !document.paragraphs[index].containers.contains(.quote) {
                    document.paragraphs[index].containers.insert(.quote, at: 0)
                }
            }
        }
    }

    /// Turns the selected paragraphs into headings of `level`, or back into normal
    /// paragraphs if they all are already. Their quotes and lists stay.
    mutating func toggleHeading(_ level: Int) -> ComposerUpdate {
        let indices = selectedParagraphs
        let isActive = indices.allSatisfy { document.paragraphs[$0].headingLevel == level }
        return editBlocks { document in
            for index in indices { document.paragraphs[index].headingLevel = isActive ? nil : level }
        }
    }

    /// Turns the selected paragraphs into code lines, or back into paragraphs.
    /// Converting drops formatting, links, headings and list membership, and spells out
    /// mentions and custom emoji.
    /// Paragraphs converted together with existing code lines join their block, language included.
    mutating func toggleCodeBlock() -> ComposerUpdate {
        let indices = selectedParagraphs
        if indices.allSatisfy({ document.paragraphs[$0].isCodeBlock }) {
            return editBlocks { document in
                for index in indices { document.paragraphs[index].containers.removeLast() }
            }
        }

        let first = document.location(of: selection.start)
        let last = document.location(of: selection.end)
        var codeBlock = document.paragraphs[indices].first(where: \.isCodeBlock)?.containers.last ?? .codeBlock()
        var paragraphs: [Paragraph] = []
        var newStart = selection.start
        var newEnd = selection.end
        var offset = 0
        for (index, paragraph) in document.paragraphs.enumerated() {
            let converts = indices.contains(index) && !paragraph.isCodeBlock
            if indices.contains(index), paragraph.isCodeBlock, let container = paragraph.containers.last {
                codeBlock = container
            }
            func mapped(_ local: Int) -> Int { converts ? paragraph.codeLineOffset(for: local) : local }
            if first.paragraph == index { newStart = offset + mapped(first.offset) }
            if last.paragraph == index { newEnd = offset + mapped(last.offset) }
            for line in converts ? paragraph.convertedToCodeLines(in: codeBlock) : [paragraph] {
                paragraphs.append(line)
                offset += line.length + 1
            }
        }

        _ = editBlocks { $0.paragraphs = paragraphs }
        selection = TextRange(start: newStart, end: newEnd)
        return makeUpdate(.replaceAll(document, selection: selection))
    }

    var canIndent: Bool {
        let indices = selectedParagraphs
        guard indices.lowerBound > 0,
              indices.allSatisfy({ document.paragraphs[$0].listStyle != nil })
        else { return false }
        let first = document.paragraphs[indices.lowerBound].containers
        let previous = document.paragraphs[indices.lowerBound - 1].containers
        return previous.starts(with: first)
    }

    var canUnindent: Bool {
        selectedParagraphs.allSatisfy {
            let paragraph = document.paragraphs[$0]
            return paragraph.listStyle != nil && paragraph.listDepth > 1
        }
    }

    mutating func indent() -> ComposerUpdate {
        let indices = selectedParagraphs
        return editBlocks { document in
            for index in indices {
                if let style = document.paragraphs[index].listStyle {
                    document.paragraphs[index].containers.append(.list(style))
                }
            }
        }
    }

    mutating func unindent() -> ComposerUpdate {
        let indices = selectedParagraphs
        return editBlocks { document in
            for index in indices { document.paragraphs[index].containers.removeLast() }
        }
    }
}

extension Document {
    /// Applies `transform` to every text run in `range`, skipping code blocks.
    /// Mentions and custom emoji take only the spoiler from it.
    mutating func mapTextStyles(in range: TextRange, _ transform: (inout TextStyle) -> Void) {
        let first = location(of: range.start)
        let last = location(of: range.end)
        for index in first.paragraph...last.paragraph where !paragraphs[index].isCodeBlock {
            let start = index == first.paragraph ? first.offset : 0
            let end = index == last.paragraph ? last.offset : paragraphs[index].length
            paragraphs[index].inlines = paragraphs[index].inlines.mappingStyles(from: start, to: end, transform)
        }
    }
}
