/// Undo and redo stacks with grouping of consecutive edits.
///
/// Typing is grouped by word: characters typed at the cursor join one undo
/// step, which ends after whitespace or when the cursor moves. Consecutive
/// deletions are grouped the same way. Every other change is its own step.
struct History: Sendable {
    struct Snapshot: Sendable {
        var document: Document
        var selection: TextRange
    }

    enum EditKind: Sendable {
        case typing
        case deleting
        case other
    }

    private(set) var undoStack: [Snapshot] = []
    private(set) var redoStack: [Snapshot] = []
    private var lastKind: EditKind?
    private var lastCursor: Int?
    var limit = 100

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Records the state before an edit, unless the edit continues the current group.
    /// `anchors` are the offsets at which the edit would continue the previous one.
    mutating func willEdit(_ kind: EditKind, from snapshot: Snapshot, anchors: [Int] = []) {
        let continuesGroup = kind != .other
            && kind == lastKind
            && lastCursor.map(anchors.contains) == true
        if !continuesGroup {
            undoStack.append(snapshot)
            if undoStack.count > limit { undoStack.removeFirst() }
        }
        redoStack.removeAll()
    }

    /// Notes where an edit left the cursor. Pass `endsGroup` to close the current group.
    mutating func didEdit(_ kind: EditKind, cursor: Int, endsGroup: Bool = false) {
        lastKind = endsGroup ? nil : kind
        lastCursor = cursor
    }

    /// Ends the current group, e.g. when the cursor moves.
    mutating func breakGroup() {
        lastKind = nil
    }

    mutating func undo(from current: Snapshot) -> Snapshot? {
        guard let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        lastKind = nil
        return previous
    }

    mutating func redo(from current: Snapshot) -> Snapshot? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        lastKind = nil
        return next
    }

    mutating func reset() {
        self = History(limit: limit)
    }
}
