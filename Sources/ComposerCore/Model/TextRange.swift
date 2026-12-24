/// A range of UTF-16 code-unit offsets into a document's rendered text.
///
/// The composer uses a single index space: offsets count UTF-16 code units of
/// ``Document/renderedText``, the same units `NSString` and `UITextView` use.
/// Paragraphs are separated by one `"\n"`, and each line break, mention or
/// custom emoji counts as exactly one code unit.
public struct TextRange: Hashable, Sendable, CustomStringConvertible {
    /// The lower bound. Always less than or equal to ``end``.
    public let start: Int
    /// The upper bound.
    public let end: Int

    /// Creates a range. The bounds are reordered if `end` is before `start`.
    public init(start: Int, end: Int) {
        self.start = min(start, end)
        self.end = max(start, end)
    }

    /// A collapsed range (a cursor) at `offset`.
    public static func cursor(_ offset: Int) -> TextRange {
        TextRange(start: offset, end: offset)
    }

    /// Whether the range is a cursor.
    public var isEmpty: Bool { start == end }

    /// The number of UTF-16 code units covered.
    public var length: Int { end - start }

    public var description: String {
        isEmpty ? "\(start)" : "\(start)..<\(end)"
    }

    func clamped(to length: Int) -> TextRange {
        TextRange(
            start: Swift.max(0, Swift.min(start, length)),
            end: Swift.max(0, Swift.min(end, length))
        )
    }
}
