# SwiftlyComposer

An open-source rich-text message composer for iOS, written in pure Swift.

It aims to cover inline and block formatting, links, mentions, suggestions, slash commands,
HTML/Markdown output and a SwiftUI composer view.
See [ROADMAP.md](ROADMAP.md) for the plan and progress.

> **Status:** 0.1.0, the first release. While the version is 0.x, minor versions may change the API.
> See [CHANGELOG.md](CHANGELOG.md).

## Installation

Add the package to your `Package.swift` (or in Xcode: File › Add Package Dependencies):

```swift
.package(url: "<repository URL>", from: "0.1.0")
```

and depend on the `SwiftlyComposer` product (or `ComposerCore` for the engine alone).

## Requirements

- Swift 6.4 / Xcode 27
- iOS 18+ (macOS 15+ for `ComposerCore`, which runs `swift test` on the host)

## Modules

| Product | Contents |
|---|---|
| `ComposerCore` | Platform-independent editing engine: document model, editing operations, action states, undo/redo, HTML and Markdown import/export, links, mentions, suggestions |
| `SwiftlyComposer` | The iOS composer: `ComposerView` (SwiftUI), `ComposerViewModel`, `ComposerTextView` (TextKit 2), styling and mention pills; re-exports `ComposerCore` |

## Using the composer

```swift
import SwiftUI
import SwiftlyComposer

struct ChatInput: View {
    @State private var composer = ComposerViewModel()

    var body: some View {
        ComposerView(
            viewModel: composer,
            placeholder: "Message",
            keyCommands: [.enter { send() }]          // Return on a hardware keyboard
        )
        Button("Bold") { composer.apply(.bold) }
            .disabled(composer.actionStates[.bold] == .disabled)
    }

    private func send() {
        let content = composer.content               // markdown (body) + html (formatted_body)
        let mentions = composer.mentionsState         // for m.mentions
        // … send it …
        composer.clear()
    }
}
```

`composer.suggestion` tells you when to show a user, room, command or emoji list, and
`composer.insertMention(_:replacing:)`, `setCommand(_:)` and `replaceText(of:with:)` complete it.
`composer.linkAction` tells a link button what to offer. See the example app for a complete
toolbar, suggestion list and link editor.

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

## Example app

```bash
cd Example && xcodegen generate && open SwiftlyComposerExample.xcodeproj
```

## Development

```bash
swift test
```

The UIKit tests need an iOS simulator. Set `TEST_RUNNER_SNAPSHOT_DIR` to also write snapshot images:

```bash
xcodebuild test -scheme SwiftlyComposer-Package -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:SwiftlyComposerTests
```

Model tests use a compact markup for documents and selections, for example `> - he<b>{llo}|</b>`
is a bullet item in a quote, with "llo" bold and selected. See
`Sources/ComposerCore/Debug/DebugMarkup.swift`.

## Documentation

DocC catalogs ship with both modules: in Xcode, choose Product › Build Documentation. Start with
*Getting started* in `SwiftlyComposer` and *Architecture* in `ComposerCore`.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for the branch model, commit message convention and tests.

## License

Apache License 2.0. See [LICENSE](LICENSE).
