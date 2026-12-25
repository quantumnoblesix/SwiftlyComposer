# SwiftlyComposer

An open-source rich-text message composer for iOS, written in pure Swift.

It has everything a chat app needs around its text field: inline and block formatting, links,
mentions, suggestions, slash commands, attachments, voice messages, HTML and Markdown output,
and a complete SwiftUI message bar. See [ROADMAP.md](ROADMAP.md) for the plan and progress.

> **Status:** 0.3.1. While the version is 0.x, minor versions may change the API.
> See [CHANGELOG.md](CHANGELOG.md).

## Installation

In Xcode, choose File › Add Package Dependencies and enter
`https://github.com/quantumnoblesix/SwiftlyComposer.git`. In a `Package.swift`:

```swift
dependencies: [
    // While the version is 0.x, minor versions may change the API.
    .package(url: "https://github.com/quantumnoblesix/SwiftlyComposer.git", .upToNextMinor(from: "0.3.1")),
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "SwiftlyComposer", package: "SwiftlyComposer"),   // or "ComposerCore", the engine alone
    ]),
]
```

### Info.plist

Only for the features you use:

| Key | Needed for |
|---|---|
| `NSMicrophoneUsageDescription` | Voice messages with `AudioRecorder`. Without it iOS closes the app when recording starts. Also adds video to the camera. |
| `NSSpeechRecognitionUsageDescription` | Transcribing voice messages on iOS 18 |
| `NSCameraUsageDescription` | The "+" menu's Camera action, which stays hidden without it |

Photos and Files use the system pickers and need no permission.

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
        ComposerBar(viewModel: composer, placeholder: "Message") { message in
            switch message {
            case .text(let content, let mentions, let mode): send(content, mentions, mode)
            case .voice(let voice, let mode): upload(voice, mode)
            case .attachments(let files, let caption, let mentions, let mode): upload(files, caption, mentions, mode)
            }
        }
        .suggestionProvider { suggestion in await members(matching: suggestion.text) }
        .onAppear {
            composer.voiceRecorder = AudioRecorder()
            composer.attachmentQueue = ComposerAttachmentQueue(maximumItemCount: 10)      // Photos, Camera, Files
        }
    }
}
```

`ComposerBar` brings a Liquid Glass field, reply and edit banners, a "+" menu with built-in
photo, camera and file pickers, a tray that collects attachments under one caption, accessory buttons inside and beside the field, a view above the
bar, a formatting toolbar, mention and command suggestions from your data, voice messages
recorded like WhatsApp (hands-free with pause and resume, or hold with slide to cancel and lock)
and Markdown shortcuts that format as you type. Link previews, silent and scheduled sending,
on-device transcription, custom emoji, Genmoji and Writing Tools are there when you want them. It follows your app's tint and font, and every
part can be themed through `ComposerTheme` or replaced with your own view. See *Getting started*
in the documentation and the example app.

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
Please report security problems privately, as [SECURITY.md](SECURITY.md) explains.

## License

Apache License 2.0. See [LICENSE](LICENSE).
