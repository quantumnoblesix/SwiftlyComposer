# Getting started

Add a message bar to a chat screen, then make it look and behave like your app.

## Add the bar

Keep a ``ComposerViewModel`` in your view's state and show a ``ComposerBar`` at the bottom:

```swift
struct ChatScreen: View {
    @State private var composer = ComposerViewModel()

    var body: some View {
        Timeline()
            .safeAreaInset(edge: .bottom) {
                ComposerBar(viewModel: composer, placeholder: "Message") { message in
                    switch message {
                    case .text(let content, let mentions, let mode):
                        send(markdown: content.markdown, html: content.html, mentions: mentions, mode: mode)
                    case .voice(let voice, let mode):
                        upload(voice.fileURL, duration: voice.duration, waveform: voice.waveform, mode: mode)
                    }
                }
            }
    }
}
```

The bar empties itself after sending. Set ``ComposerViewModel/returnKeyBehavior`` to `.send`
to send with Return; Shift-Return then starts a new paragraph on a hardware keyboard.

## Attachments, suggestions and banners

```swift
ComposerBar(viewModel: composer, placeholder: "Message", onSend: send)
    .attachmentMenu {
        Button("Photo Library", systemImage: "photo") { showPhotos = true }
        Button("File", systemImage: "doc") { showFiles = true }
    }
    .attachmentButton(placement: .insideField(.trailing))
    .suggestions { suggestion in
        ComposerSuggestionList(items: members(matching: suggestion), theme: composer.theme) { item in
            composer.insertMention(mention(for: item), replacing: suggestion)
        }
    }
```

The "+" menu also offers "Text formatting", which shows the formatting toolbar. Call
``ComposerViewModel/startReply(_:)`` or ``ComposerViewModel/startEditing(_:html:)`` to show
the reply or edit banner; Escape or the banner's close button cancels. Replace the banners with
``ComposerBar/header(_:)`` and the send button with ``ComposerBar/sendButton(_:)``.

## Formatting

Formatting is both automatic and manual. ``ComposerViewModel/autoFormatting`` converts
Markdown shortcuts while typing: `- `, `1. ` and `> ` at the start of a line, three backticks
and Return for a code block, and `**bold**`, `*italic*`, `~~strike~~` or backticks around
text; set it to `[]` for manual formatting only. Manual formatting comes
from the toolbar, the selection's "Format" menu and ⌘B / ⌘I / ⌘U.

## Voice messages

Set a recorder to show a microphone while the field is empty:

```swift
composer.voiceRecorder = AudioRecorder()      // AAC; or your own VoiceMessageRecorder
composer.voiceRecordingGesture = .hold        // hold to record, like WhatsApp and Telegram
```

With `.tap`, tap to start and stop, then listen before sending. With `.hold`, hold the
microphone to record and release to send; slide left to cancel or up to lock and continue
hands-free. A simple tap on the microphone also starts a hands-free recording.

## Make it yours

A ``ComposerTheme`` sets fonts, colours, icons, metrics, strings and the surface (Liquid Glass
on iOS 26 and later, a material or a solid colour):

```swift
var theme = ComposerTheme.with(font: ComposerStyle.font(named: "Satoshi-Regular", size: 16), accent: .teal)
theme.surface = .solid(Color(.secondarySystemBackground))
theme.waveform = .bottomBars
theme.strings.send = String(localized: "Send")
composer.theme = theme
composer.mentionRenderer = PillMentionRenderer(appearance: .text(prefix: "@"))
```

Draw waveforms your own way with ``ComposerBar/voiceWaveform(_:)``.
