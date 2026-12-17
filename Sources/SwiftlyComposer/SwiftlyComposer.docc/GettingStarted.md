# Getting started

Add a composer to a chat screen, with a toolbar, suggestions and sending.

## Add the composer

Keep a ``ComposerViewModel`` in your view's state and show it with ``ComposerView``:

```swift
struct ChatInput: View {
    @State private var composer = ComposerViewModel()

    var body: some View {
        HStack(alignment: .bottom) {
            ComposerView(viewModel: composer, placeholder: "Message",
                         keyCommands: [.enter { send() }])
            Button("Send", action: send)
                .disabled(composer.isEmpty)
        }
    }

    private func send() {
        let content = composer.content         // Markdown body and HTML formatted_body
        let mentions = composer.mentionsState   // for m.mentions
        // … send the message …
        composer.clear()
    }
}
```

The view grows with its content between ``ComposerViewModel/minHeight`` and
``ComposerViewModel/maxCompressedHeight``; set ``ComposerViewModel/isMaximised`` to give it
``ComposerViewModel/maxExpandedHeight``. Call ``ComposerViewModel/focus()`` to show the keyboard.

## Build a toolbar

``ComposerViewModel/actionStates`` holds the state of every formatting action at the
selection: enabled, reversed (active) or disabled. Apply an action with
``ComposerViewModel/apply(_:)``:

```swift
let state = composer.actionStates[.bold] ?? .disabled
Button("Bold") { composer.apply(.bold) }
    .disabled(state == .disabled)
    .background(state == .reversed ? Color.accentColor.opacity(0.2) : .clear)
```

For links, ``ComposerViewModel/linkAction`` says whether to ask for a URL, for a URL and text,
or to offer editing an existing link; then call ``ComposerViewModel/setLink(_:)``,
``ComposerViewModel/setLink(_:text:)`` or ``ComposerViewModel/removeLinks()``.

## Show suggestions

When the user types `@ali`, `#ro`, `/sh` or `:smi`, ``ComposerViewModel/suggestion`` holds the
pattern. Show matching items and complete the suggestion:

```swift
if let suggestion = composer.suggestion, suggestion.key == .at {
    Button("Alice") {
        composer.insertMention(
            Mention(kind: .user, url: "https://matrix.to/#/@alice:example.org", displayText: "Alice"),
            replacing: suggestion
        )
    }
}
```

Use ``ComposerViewModel/setCommand(_:)`` for slash commands and
``ComposerViewModel/replaceText(of:with:appendSpace:)`` for emoji.

## Customise the look

Pass a ``ComposerStyle`` to change fonts, colours, list indentation and the look of quotes and
code blocks, and a ``MentionRenderer`` to draw mentions your own way, for example with avatars.

## Handle pasted files

Text and HTML are pasted into the composer. To receive pasted images, videos and files, pass a
`pasteHandler` to ``ComposerView``.
