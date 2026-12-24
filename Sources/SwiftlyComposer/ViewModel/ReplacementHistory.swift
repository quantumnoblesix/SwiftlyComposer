#if canImport(UIKit)

/// Undo for changes that the engine has no single undoable step for, such as replacing the
/// whole content with what Writing Tools made of it.
///
/// Such a change starts a new model with an empty history of its own. The model from before
/// it, history included, is kept here and comes back once the new one has nothing left to undo.
struct ReplacementHistory {
    private var earlier: [ComposerModel] = []
    /// Replacements that were undone, and how many of the engine's own steps have been
    /// undone since; those are redone first.
    private var later: [(model: ComposerModel, stepsBehind: Int)] = []

    var canUndo: Bool { !earlier.isEmpty }
    var canRedo: Bool { !later.isEmpty }

    /// Records the model before its content is replaced.
    mutating func willReplace(_ model: ComposerModel) {
        earlier.append(model)
        later.removeAll()
    }

    /// Call after an ordinary change. If the engine can't undo it, it cleared its history
    /// (new content was loaded), so the replacements before it are forgotten too.
    mutating func didEdit(canUndo: Bool) {
        later.removeAll()
        if !canUndo { earlier.removeAll() }
    }

    mutating func undo(_ model: inout ComposerModel) -> ComposerUpdate {
        let update = model.apply(.undo)
        guard case .keep = update.textUpdate else {
            if !later.isEmpty { later[later.count - 1].stepsBehind += 1 }
            return update
        }
        guard let previous = earlier.popLast() else { return update }
        later.append((model, 0))
        return Self.switchModel(&model, to: previous)
    }

    mutating func redo(_ model: inout ComposerModel) -> ComposerUpdate {
        if let next = later.last, next.stepsBehind == 0 {
            later.removeLast()
            earlier.append(model)
            return Self.switchModel(&model, to: next.model)
        }
        let update = model.apply(.redo)
        if case .keep = update.textUpdate { return update }
        if !later.isEmpty { later[later.count - 1].stepsBehind -= 1 }
        return update
    }

    /// Brings another model's content and history back, with the settings in use now.
    private static func switchModel(_ model: inout ComposerModel, to other: ComposerModel) -> ComposerUpdate {
        var other = other
        other.mentionDetector = model.mentionDetector
        other.customSuggestionPatterns = model.customSuggestionPatterns
        other.characterLimit = model.characterLimit
        other.autoFormatting = model.autoFormatting
        model = other
        var update = model.select(model.selection)
        update.textUpdate = .replaceAll(model.document, selection: model.selection)
        return update
    }
}
#endif
