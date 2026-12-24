#if canImport(UIKit)
import Observation

/// The rows of the suggestion list and the one the keyboard has highlighted.
///
/// The bar puts the provider's items here and shows ``items``; ``TextViewSync`` moves
/// the highlight and chooses rows as keys are pressed.
@MainActor
@Observable
final class SuggestionNavigator {
    /// The rows to show. Empty while nothing is suggested and after Escape.
    private(set) var items: [ComposerSuggestionItem] = []
    /// The index of the highlighted row in ``items``, or `nil` while there are none.
    private(set) var highlightedIndex: Int?

    /// Completes the message with a row chosen from the keyboard.
    @ObservationIgnored var choose: ((ComposerSuggestionItem) -> Void)?

    /// What the items were found for, if known.
    @ObservationIgnored private var suggestion: SuggestionPattern?
    /// The suggestion whose list was closed with Escape. It stays closed while the same word is typed.
    @ObservationIgnored private var dismissed: SuggestionPattern?

    var highlightedItem: ComposerSuggestionItem? { highlightedIndex.map { items[$0] } }

    /// Replaces the rows and highlights the first one.
    ///
    /// Pass the suggestion the rows were found for, or `nil` once nothing is being
    /// suggested. After Escape, rows for the same word are ignored.
    func setItems(_ items: [ComposerSuggestionItem], for suggestion: SuggestionPattern? = nil) {
        if let dismissed, let suggestion, dismissed.isSameWord(as: suggestion) {
            show([], for: suggestion)
        } else {
            dismissed = nil
            show(items, for: suggestion)
        }
    }

    private func show(_ items: [ComposerSuggestionItem], for suggestion: SuggestionPattern?) {
        self.items = items
        self.suggestion = suggestion
        highlightedIndex = items.isEmpty ? nil : 0
    }

    /// Whether there are rows for the word being typed, rather than left over from another one.
    func hasItems(for current: SuggestionPattern) -> Bool {
        !items.isEmpty && suggestion?.isSameWord(as: current) != false
    }

    /// Moves the highlight down (or up, for negative offsets), continuing at the other end.
    func moveHighlight(by offset: Int) {
        guard let highlightedIndex else { return }
        let count = items.count
        self.highlightedIndex = ((highlightedIndex + offset) % count + count) % count
    }

    /// Chooses the highlighted row. Returns `false` if there is nothing to choose.
    func chooseHighlighted() -> Bool {
        guard let highlightedItem, let choose else { return false }
        choose(highlightedItem)
        return true
    }

    /// Closes the list until another word is suggested for, `current` being the one typed now.
    func dismiss(_ current: SuggestionPattern) {
        show([], for: nil)
        dismissed = current
    }
}

private extension SuggestionPattern {
    /// Whether both are the same word at different stages of typing.
    func isSameWord(as other: SuggestionPattern) -> Bool {
        key == other.key && range.start == other.range.start
    }
}
#endif
