/// A nested view of a document's flat paragraph list, as HTML and Markdown
/// need it.
indirect enum Block: Equatable {
    case paragraph([Inline])
    case heading(level: Int, [Inline])
    case quote([Block])
    /// A list; each item is a list of blocks.
    case list(ListStyle, start: Int, items: [[Block]])
    case codeBlock(language: String?, lines: [String])
}

enum BlockTree {
    /// Groups paragraphs into blocks.
    ///
    /// Consecutive paragraphs that share the container at `depth` form one
    /// block. Inside a list, a paragraph whose innermost container is that
    /// list starts a new item; deeper paragraphs (nested lists, code) belong
    /// to the item before them.
    static func build(_ paragraphs: ArraySlice<Paragraph>, depth: Int = 0) -> [Block] {
        var blocks: [Block] = []
        var index = paragraphs.startIndex
        while index < paragraphs.endIndex {
            let paragraph = paragraphs[index]
            guard depth < paragraph.containers.count else {
                blocks.append(paragraph.headingLevel.map { .heading(level: $0, paragraph.inlines) } ?? .paragraph(paragraph.inlines))
                index += 1
                continue
            }

            let container = paragraph.containers[depth]
            var end = index + 1
            while end < paragraphs.endIndex,
                  paragraphs[end].containers.count > depth,
                  paragraphs[end].containers[depth] == container {
                end += 1
            }
            let group = paragraphs[index..<end]

            switch container {
            case .quote:
                blocks.append(.quote(build(group, depth: depth + 1)))
            case .codeBlock(let language):
                blocks.append(.codeBlock(language: language, lines: group.map(\.plainText)))
            case .list(let style, let start):
                var items: [ArraySlice<Paragraph>] = []
                var itemStart = group.startIndex
                for i in group.indices.dropFirst() where group[i].containers.count == depth + 1 {
                    items.append(group[itemStart..<i])
                    itemStart = i
                }
                items.append(group[itemStart...])
                blocks.append(.list(style, start: start, items: items.map { build($0, depth: depth + 1) }))
            }
            index = end
        }
        return blocks
    }
}
