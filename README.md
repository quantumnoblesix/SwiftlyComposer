# SwiftlyComposer

An open-source rich-text message composer for iOS, written in pure Swift.

It aims to cover inline and block formatting, links, mentions, suggestions, slash commands,
HTML/Markdown output and a SwiftUI composer view.
See [ROADMAP.md](ROADMAP.md) for the plan and progress.

> **Status:** early development. The editing engine (`ComposerCore`) is feature-complete:
> formatting, HTML/Markdown, links, mentions and suggestions. The UI layer is next.

## Requirements

- Swift 6.4 / Xcode 27
- iOS 18+ (macOS 15+ for `ComposerCore`, which runs `swift test` on the host)

## Modules

| Product | Contents |
|---|---|
| `ComposerCore` | Platform-independent editing engine: document model, editing operations, action states, undo/redo, HTML and Markdown import/export, links, mentions, suggestions |
| `SwiftlyComposer` | The composer UI (coming in M4); re-exports `ComposerCore` |

## Using the engine

```swift
import ComposerCore

var composer = ComposerModel()
composer.replaceText("Hello")
composer.select(TextRange(start: 0, end: 5))
composer.apply(.bold)

composer.actionStates[.bold]   // .reversed
composer.plainText             // "Hello"
```

Every mutating call returns a `ComposerUpdate` that tells the UI what to re-render and which
toolbar actions are enabled, active or disabled.

```swift
composer.setContent(markdown: "**Hi** there\n- one\n- two")
composer.html                 // "<p><strong>Hi</strong> there</p><ul><li>one</li><li>two</li></ul>"
composer.content.html         // message HTML for `formatted_body`
composer.content.markdown     // Markdown for `body`
```

Mentions and suggestions:

```swift
composer.replaceText(" @ali")
if let suggestion = composer.suggestionPattern {      // .at, text "ali"
    composer.insertMention(
        Mention(kind: .user, url: "https://matrix.to/#/@alice:example.org", displayText: "Alice"),
        replacing: suggestion
    )
}
composer.mentionsState.userIDs                        // ["@alice:example.org"]
```

## Dependencies

- [swift-markdown](https://github.com/swiftlang/swift-markdown) (Apache-2.0) for Markdown parsing.

## Development

```bash
swift test
```

Model tests use a compact markup for documents and selections, for example `> - he<b>{llo}|</b>`
is a bullet item in a quote, with "llo" bold and selected. See
`Sources/ComposerCore/Debug/DebugMarkup.swift`.

## License

Apache License 2.0. See [LICENSE](LICENSE).
