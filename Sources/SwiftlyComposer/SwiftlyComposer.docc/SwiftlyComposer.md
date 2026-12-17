# ``SwiftlyComposer``

A rich-text message composer for iOS, in SwiftUI.

## Overview

`SwiftlyComposer` puts the `ComposerCore` editing engine behind a SwiftUI view. It supports
inline and block formatting, links, mentions shown as pills, suggestions for users, rooms,
commands and emoji, HTML and Markdown output, rich paste, undo, and a Markdown editing mode.
Typing goes through UIKit natively, so autocorrection, predictions, dictation and IME input
behave as in any text view, and right-to-left paragraphs are laid out and decorated correctly.

```swift
@State private var composer = ComposerViewModel()

var body: some View {
    ComposerView(viewModel: composer, placeholder: "Message",
                 keyCommands: [.enter { send() }])
}
```

## Topics

### Essentials

- <doc:GettingStarted>
- ``ComposerView``
- ``ComposerViewModel``

### Appearance

- ``ComposerStyle``
- ``BlockStyle``
- ``MentionRenderer``
- ``PillMentionRenderer``

### Input

- ``ComposerKeyCommand``
- ``ComposerTextView``
