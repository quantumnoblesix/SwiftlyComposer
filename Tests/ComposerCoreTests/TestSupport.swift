@testable import ComposerCore

/// Creates a model from debug markup, e.g. `"- he<b>{llo}|</b>"`.
func model(_ markup: String) -> ComposerModel {
    ComposerModel(debugMarkup: markup)
}

extension ComposerModel {
    /// Types `text` one character at a time, like a keyboard.
    mutating func type(_ text: String) {
        for character in text {
            replaceText(String(character))
        }
    }
}
