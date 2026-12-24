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
                    case .attachments(let files, let caption, let mentions, let mode):
                        upload(files, caption: caption.html, mentions: mentions, mode: mode)
                    }
                }
            }
    }
}
```

The bar empties itself after sending. Set ``ComposerViewModel/returnKeyBehavior`` to `.send`
to send with Return; Shift-Return then starts a new paragraph on a hardware keyboard.
⌘Return always sends.

Set ``ComposerViewModel/onContentChange`` to hear about every change, for example to send typing
notifications.

## The "+" button and attachments

The "+" button opens a menu of ``ComposerAttachmentAction``s. Out of the box it offers
Photos (the system picker, which needs no permission), Camera (shown when the app has an
`NSCameraUsageDescription`), Files and Text formatting; the first three appear once the bar
has somewhere to deliver what is picked:

```swift
ComposerBar(viewModel: composer, placeholder: "Message", onSend: send)
    .onAttachments { attachments in upload(attachments) }   // ComposerAttachment: kind, fileURL, contentType
    .attachmentActions([
        .photoLibrary,
        .camera.title("Take Photo"),
        .custom(id: "location", title: "Location", image: Image(systemName: "location")) { shareLocation() },
        .textFormatting,
    ])
    .attachmentButton(placement: .insideField(.trailing))   // or .leading (the default)
```

Remove, reorder or rename the built-in actions, add your own, or add any menu content with
``ComposerBar/attachmentMenu(_:)``. ``ComposerBar/leadingButton(_:)-(ComposerLeadingButton)`` hides the button
(`.hidden`), and ``ComposerBar/leadingButton(_:)-(()->Content)`` replaces it with your own view.

Files and photos pasted into the field or dropped on the bar reach the same `onAttachments`
handler. Pass a `pasteHandler` to the bar to load them yourself.

### Collect attachments under one caption

With a ``ComposerAttachmentQueue``, files wait in a tray above the text until the user sends them
together, with what is written as their caption. They arrive as
``ComposerMessage/attachments(_:caption:mentions:mode:)`` instead of in `onAttachments`:

```swift
composer.attachmentQueue = ComposerAttachmentQueue(maximumItemCount: 10, maximumFileSize: 50_000_000)
```

The tray shows thumbnails, what is still loading and what failed, and the bar explains what goes over a
limit. The queue removes the place where photos and videos were taken, except from the few videos where
that isn't possible; see ``ComposerAttachmentQueue/removesLocation``, which also turns it off.
Attachments aren't part of a draft.

### Genmoji and stickers

A message's text can't hold the images the keyboard inserts. Receive them with
``ComposerBar/onInsertedImage(_:)`` to send them; the keyboard offers Genmoji only then.

## Accessory buttons

``ComposerBar/fieldAccessory(_:visibility:_:)`` puts a button inside the field, like a sticker
button, and ``ComposerBar/trailingAccessory(visibility:_:)`` puts buttons before the send
button, like a camera button. Each shows always or only while the field is empty:

```swift
.fieldAccessory(.trailing) {
    ComposerFieldButton(Image(systemName: "face.smiling"), label: "Stickers") { showStickers() }
}
.trailingAccessory(visibility: .whileEmpty) {
    ComposerCircleButton(Image(systemName: "camera"), label: "Camera") { openCamera() }
}
```

``ComposerFieldButton`` and ``ComposerCircleButton`` match the bar; custom views can read the
bar's theme from `EnvironmentValues.composerTheme`.

## The send and microphone buttons

Replace the send button with ``ComposerBar/sendButton(_:)``; it is also used to send a voice
recording. Replace the microphone's look with ``ComposerBar/recordButton(_:)``: the bar keeps
handling taps and holds, and your view gets a ``VoiceRecordButtonState`` (held or not, input level,
lock and cancel progress).

## Suggestions and the view above the bar

Mentions, rooms, commands and emoji are typed as `@ali`, `#ra`, `/sh` and `:smi`. The bar
detects them, shows the list above the field and completes the chosen row; your app supplies
only the rows, because who can be mentioned is your app's knowledge:

```swift
.suggestionProvider { suggestion in
    switch suggestion.key {
    case .at: [.atRoom()] + await room.members(matching: suggestion.text).map { .user(id: $0.id, displayName: $0.name) }
    case .slash: commands.filter { $0.hasPrefix(suggestion.text) }.map { .command($0) }
    case .colon: emoji(matching: suggestion.text).map { .emoji($0.value, shortcode: $0.name) }
    default: []
    }
}
```

On a hardware keyboard the arrow keys move through the list, Tab and Return choose a row, and Escape
closes it.

Emoji with images of your own complete with
``ComposerSuggestionItem/customEmoji(_:image:)``. Give the composer your image loader to draw them;
until an image is there, the emoji shows as its `:shortcode:`:

```swift
composer.customEmojiRenderer = ImageCustomEmojiRenderer { emoji, refresh in
    if let image = images.cached(emoji.url) { return image }
    Task { if await images.load(emoji.url) { refresh() } }
    return nil
}
```

Links already in content you load or paste become mention pills when a rule recognises them.
Matrix permalinks are recognised by default; add rules for your own links, or replace the list:

```swift
composer.mentionRules.append(.urlPrefix("https://chat.example.com/u/", kind: .user))
composer.mentionRules.append(.urlPattern(#"^myapp://room/(.+)$"#, kind: .room))
```

If someone may not mention others, set ``ComposerViewModel/allowsMentions`` to `false`: `@` and
`#` then suggest nothing and the sent mentions stay empty.

For a list of your own, use ``ComposerBar/suggestions(_:)`` and complete with
``ComposerViewModel/complete(_:with:)``. ``ComposerBar/topAccessory(_:)`` adds any view above the
bar, such as a reply preview with media, a link preview or a typing indicator.

Call ``ComposerViewModel/startReply(_:)`` or ``ComposerViewModel/startEditing(_:html:)`` to show
the reply or edit banner inside the field; Escape or the banner's close button cancels. Replace
the banners with ``ComposerBar/header(_:)``.

## Replies, edits and drafts

An edit sets aside what was being written, with its reply, and brings it back once the edit is
sent or cancelled. Pass a ``ComposerEdit/Kind`` to edit a caption instead of a message, and use
``ComposerBar/onEditLastMessage(_:)`` to start editing with Up Arrow from an empty field:

```swift
composer.startEditing(ComposerEdit(id: photo.id, kind: .editCaption), html: photo.captionHTML)
```

``ComposerViewModel/draft`` is `Codable` and remembers the reply or edit it belongs to. Save it
when the user leaves, and restore it when they come back:

```swift
.onDisappear { drafts.save(composer.draft, for: room) }
.task { if let draft = await drafts.load(for: room) { composer.restore(draft) } }
```

If your app stores only the ID of the message replied to, restore the draft with a
``ComposerReply`` whose `isLoading` is `true`, and call ``ComposerViewModel/updateReply(_:)`` once
you have the message.

## Silent and scheduled messages

Holding the send button offers other ways to send, once the bar's handler receives the
``ComposerSendDetails``:

```swift
ComposerBar(viewModel: composer) { message, details in
    send(message, silently: details.delivery.isSilent, at: details.delivery.date)
}
.sendOptions([.silent, .schedule])
```

Your app does the scheduling. If you send voice messages with ``ComposerBar/onSendVoiceMessage(_:)-((VoiceMessage,ComposerMode)->Void)``,
use the version whose handler also takes a ``ComposerDelivery``.

## Link previews

Loading a page tells its site the user's IP address and what they are writing, so previews are off
until you choose who loads them: ``SystemLinkPreviewProvider`` from the device, or a
``ComposerLinkPreviewProvider`` of your own that goes through your server.

```swift
composer.linkPreviewProvider = SystemLinkPreviewProvider()
```

The card shows above the text and arrives as ``ComposerSendDetails/linkPreview``.

## Long messages

``ComposerBar/expandHandle(_:)`` adds a handle at the top of the field to drag it taller, always
or only while the formatting toolbar shows.

## Formatting

Formatting is both automatic and manual. ``ComposerViewModel/autoFormatting`` converts
Markdown shortcuts while typing: `- `, `1. `, `> ` and `# ` to `###### ` at the start of a line, three backticks
and Return for a code block, and `**bold**`, `*italic*`, `~~strike~~`, `||spoiler||` or backticks
around text; set it to `[]` for manual formatting only. Manual formatting comes
from the toolbar, the selection's "Format" menu, ⌘B / ⌘I / ⌘U, and ⌘K for links. Pasting a web address over selected
text links it. Choose the toolbar's buttons with ``ComposerBar/formattingActions(_:)``.

Writing Tools can rewrite a message where the device has them, leaving mentions, code, links and spoilers
alone; ``ComposerViewModel/allowsWritingTools`` turns that off.

## Voice messages

Set a recorder to show a microphone while the field is empty:

```swift
composer.voiceRecorder = AudioRecorder()      // AAC; or your own VoiceMessageRecorder
composer.voiceRecordingGesture = .hold        // hold to record, like WhatsApp and Telegram
```

Recording works like WhatsApp. A tap records hands-free: a capsule shows the timer and the live
waveform above delete, pause and send buttons. Pausing turns the capsule into a player of the
recording so far, and the middle button continues recording into the same message. With
`.hold`, holding the microphone records and releasing sends; slide left to cancel, or up to the
lock to continue hands-free. ``ComposerBar/voiceRecordingAccessory(_:)`` adds a view at the end
of the capsule, such as a "view once" toggle.

A phone call, or leaving the app or the screen, pauses the recording; it never continues by
itself. While replying, the banner stays above the recording.

To keep the recording on screen until it is uploaded, send it with
``ComposerBar/onSendVoiceMessage(_:)-((VoiceMessage,ComposerMode)->Void)``. If your handler throws, an alert says so and the recording
can be sent again:

```swift
.onSendVoiceMessage { voice, mode in try await room.upload(voice, mode: mode) }
```

Set a ``ComposerViewModel/voiceTranscriber`` to offer turning a recording into text before it is
sent; the words go along as ``VoiceMessage/transcript``. ``OnDeviceVoiceTranscriber`` never sends the audio
anywhere. On iOS 18 it needs an `NSSpeechRecognitionUsageDescription`:

```swift
composer.voiceTranscriber = OnDeviceVoiceTranscriber()
```

Recorders of your own can pause by implementing ``VoiceMessageRecorder/pause()`` and
``VoiceMessageRecorder/resume()``; recorders that can't offer a stop button instead.

## Make it yours

The composer follows the app: its buttons use the SwiftUI tint, and on iOS 26 and later its text
uses the font set with `font(_:)`. A ``ComposerTheme`` overrides any of it, along with icons,
metrics, strings and the surface (Liquid Glass on iOS 26 and later, a material or a solid colour).
Set ``ComposerTheme/default`` once to style every composer:

```swift
var theme = ComposerTheme.with(font: ComposerStyle.font(named: "Satoshi-Regular", size: 16), accent: .teal)
theme.surface = .solid(Color(.secondarySystemBackground))
theme.waveform = .bottomBars
theme.strings.send = String(localized: "Send")
ComposerTheme.default = theme
```

``ComposerTheme/barStyle`` chooses how the parts sit: `.separated` (the default) gives the
field and each button its own surface; `.unified` puts the whole bar in one glass capsule with
the buttons and the field flat inside it, like WhatsApp. Text that wraps takes the capsule's full
width, with every line above the buttons, which line its bottom edge:

```swift
ComposerTheme.default.barStyle = .unified
```

Six waveform styles are built in. Add your own with a ``VoiceWaveformRenderer``
(`VoiceWaveformStyle(renderer:)`), or replace the view with ``ComposerBar/voiceWaveform(_:)``.
