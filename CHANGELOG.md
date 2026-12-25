# Changelog

All notable changes to this project are documented here. The project follows
[Semantic Versioning](https://semver.org); while the version is 0.x, minor versions may change the API.

## 0.3.1 — 2026-12-25

- Fixed a crash on devices when `ComposerBar` appears: creating the bar's view type overflowed the main thread's stack. It now takes about a fifth of the stack it did.

## 0.3.0 — 2026-12-25

### Replies, edits and drafts
- `ComposerDraft` remembers the reply or edit it belongs to, and what an edit set aside. Drafts saved by earlier versions still load.
- Sending an edit brings back the draft from before it, with its reply; it used to be lost.
- `ComposerEdit.Kind`: edit a message, add a caption or edit a caption.
- `ComposerReply.isLoading` and `updateReply(_:)`, for a reply whose message is still being fetched.
- `onEditLastMessage(_:)`: Up Arrow in an empty field on a hardware keyboard.

### Composer bar
- Files and photos can be dropped on the bar. Dropped and pasted ones reach `onAttachments(_:)` unless the app passes a `pasteHandler`.
- `expandHandle(_:)`: a handle to drag the field taller, hidden, always shown, or shown while formatting.
- `onSendVoiceMessage(_:)`: an async handler that keeps the recording on screen until it is sent, and to try again if it fails.
- The reply banner stays visible while recording hands-free, and replying to another message keeps the recording.
- `allowsMentions` turns mentions off; `onContentChange` reports every change; ⌘Return sends.
- `characterCount` and `isOverCharacterLimit` on `ComposerViewModel`.
- Reduce Motion: the bar and voice controls fade in place instead of springing, sliding and morphing.
- Toolbar buttons are 44 points and follow Dynamic Type, with the large content viewer; `formattingActions(_:)` chooses them.

### Attachments
- `ComposerViewModel.attachmentQueue`: picked, pasted and dropped files wait in a tray with thumbnails, loading and error states, retry and limits, and are sent together with a caption as the new `ComposerMessage.attachments` (source-breaking for exhaustive switches). Without a queue, `onAttachments(_:)` works as before.
- The queue removes the location from photos and videos. `ComposerAttachment` has `pixelSize`, `duration` and `fileSize`.
- `onInsertedImage(_:)`: Genmoji, stickers and images from the keyboard.

### Sending
- The bar's handler can take `ComposerSendDetails` as a second argument, with the link preview and the delivery.
- `sendOptions(_:)`: hold the send button to send silently, schedule, or run actions of your own.
- Link previews, off until `linkPreviewProvider` is set; `SystemLinkPreviewProvider` loads them on the device.
- `voiceTranscriber`: turn a recording into text on the device before sending it.

### Writing
- Headings, spoilers and custom emoji in the field, HTML and Markdown, with `# ` and `||text||` shortcuts. `InlineFormat`, `Inline` and `ComposerAction` have new cases (source-breaking for exhaustive switches).
- Arrow keys, Tab, Return and Escape control the suggestion list. With Return set to send, it chooses the highlighted row first. Rows grow with Dynamic Type.
- ⌘K edits links, and pasting a web or email address over selected text links it.
- Writing Tools rewrites a message as one undo step and leaves mentions, code, links and spoilers alone.

### Engine
- Code blocks keep their language, from ```` ```swift ````, HTML and Markdown. `BlockContainer.codeBlock` is now `codeBlock(language:)` (source-breaking for code that uses it).

### Fixes
- The character limit applies to rich paste, Return, link text and Markdown mode, and typed characters past it no longer stay visible. Content over the limit can't be sent.
- Recording pauses when a call comes in, the app goes to the background or the bar leaves the screen.
- Other apps' audio resumes after listening to a recording, and Bluetooth microphones can be used.
- Every recording error has a message, and a denied microphone offers a button to Settings.
- The bar always calls the latest `onSend`; it kept the first one it was given.
- The microphone no longer replaces the send button next to typed text when sending isn't allowed.
- Empty first and last lines of a code block survive HTML, and Return over a selection from code into formatted text leaves plain code.
- Nested HTML blocks no longer add an empty paragraph, and text such as `&amp;` survives Markdown.
- Images without a mention can't leave invisible characters in the message.

## 0.2.0 — 2026-12-22

### Composer bar
- `ComposerBar`: a complete message bar with a Liquid Glass field (material fallback before iOS 26), reply and edit banners, suggestion list, character-limit counter, formatting toolbar and send button.
- "+" button placed left of the field or inside it, with a custom label; `leadingButton(.hidden)` removes it and `leadingButton { … }` replaces it with your own view.
- "+" menu of `ComposerAttachmentAction`s: built-in Photos (system picker, no permission), Camera (shown when the app has a camera usage description) and Files actions that deliver `ComposerAttachment`s to `onAttachments(_:)`, plus Text formatting. Reorder, rename or remove them with `attachmentActions(_:)` and add your own with `.custom`; `attachmentMenu { … }` adds any extra menu items.
- `fieldAccessory(_:visibility:_:)` puts buttons inside the field (like a sticker button) and `trailingAccessory(visibility:_:)` puts buttons before the send button (like a camera button), shown always or only while the field is empty; `ComposerFieldButton` and `ComposerCircleButton` match the bar's look, and `EnvironmentValues.composerTheme` gives custom views the bar's theme.
- Custom send button through `sendButton(_:)` and custom microphone through `recordButton(_:)` (the bar keeps the tap and hold gestures; the view gets `VoiceRecordButtonState`); the microphone and send buttons morph with a spring animation.
- `suggestionProvider { suggestion in … }`: the app supplies only the rows for `@`, `#`, `/` and `:` (async, re-run per keystroke); the bar shows them above the field and completes the chosen one. `ComposerSuggestionItem.user`, `.room`, `.atRoom`, `.command` and `.emoji` carry their completion (`ComposerViewModel.complete(_:with:)`); `suggestions { … }` still allows a fully custom list.
- `topAccessory { … }`: a view of your own above the bar, such as a reply preview with media or a typing indicator.
- Reply and edit modes (`startReply`, `startEditing`, `cancelMode`, Escape); unchanged edits aren't sent.
- `returnKeyBehavior` (`.newline` / `.send`), character limit, drafts (`draft`, `restore`).

### Mentions
- Mention rules: `composer.mentionRules` (or `MentionRules` for the engine) decides which links become mentions when content is loaded or pasted, tried in order. `MentionRule.defaults` (Matrix permalinks) stays unless replaced; add `.urlPrefix(_:kind:)`, `.urlPattern(_:kind:)` (regular expression, first capture = ID) or your own closure. `MentionsState` reads IDs through the same rules.

### Formatting
- Auto formatting while typing: `- `, `1. `, `> `, ```` ``` ```` and `**bold**`, `*italic*`, `~~strike~~`, `` `code` ``; each switchable through `AutoFormatting`, and undoable.
- A "Format" submenu in the selection's edit menu.

### Voice messages
- Recording like WhatsApp. Hands-free (a tap, or a locked hold) replaces the bar with a capsule showing the timer and a live waveform scrolling in from the right, above delete, pause and send buttons. Pausing turns the capsule into a player of the recording so far, and the middle button continues recording into the same message.
- Hold to record: release to send, slide left to cancel, slide up to the tall lock capsule to continue hands-free. The hold controls appear only once a press outlasts a tap, so a tap goes straight to hands-free.
- Starting and ending hands-free recording morphs the bar: the field (or the shared capsule) turns into the recording capsule, "+" into delete and the microphone into send, and back; the timer's digits roll and play/pause swap with a symbol animation.
- `voiceRecordingAccessory { … }` adds a view at the end of the recording capsule, such as a "view once" toggle.
- `AudioRecorder` (AAC) behind the `VoiceMessageRecorder` protocol, which gains optional `pause()` / `resume()` (`supportsPausing`). `AudioRecorder` pauses by finishing a segment and joins the segments into one file. Recorders that can't pause offer a stop button instead; maximum duration.
- Six waveform styles (`bars`, `bottomBars`, `line`, `envelope`, `dots`, `spectrum`). Add your own to the set with a `VoiceWaveformRenderer` (`VoiceWaveformStyle(renderer:)`), or replace the waveform view with `voiceWaveform { … }`.

### Theming
- `ComposerTheme`: colours, fonts (custom fonts that scale with Dynamic Type), icons, metrics, strings and surface.
- Mention pills as capsules or as styled text (`PillMentionRenderer(appearance:)`).
- The composer follows the app by default: buttons use the SwiftUI `tint(_:)` (the accent colour unless changed; `colors.accent` is now optional), and on iOS 26 and later the text and chrome use the font set with `font(_:)` unless the theme chooses one.
- `ComposerTheme.barStyle`: `.separated` (each part on its own surface, the default) or `.unified` (one glass capsule around the whole bar with the buttons and field flat inside, like WhatsApp; the recording view too). When text wraps, it takes the capsule's full width and every line stays above the buttons, which line the bottom edge. `Metrics.containerCornerRadius` and `containerPadding` shape it.
- `ComposerTheme.default`: set once at launch to style every composer created without a theme.

### Example app
- Built-in Photos / Camera / Files plus Location and Poll in the "+" menu, a sticker button in the field, a camera button beside it, suggestions from a data provider, a "view once" toggle in the recording capsule, a typing indicator above the bar, and a simulated microphone that pauses.
- UI tests for hands-free recording with pause and resume, the camera button hiding while typing, and the sticker button.

### Fixes
- Holding the microphone and sliding up didn't record in the default setup: the default gesture was `.tap`, which doesn't hold. `.hold` is now the default (a tap records hands-free, a hold records until release).
- Starting a voice message hides the formatting toolbar.
- Haptics can be felt when a recording starts, pauses, locks or is cancelled: iOS silences them while the microphone is in use, so the start haptic now plays just before it opens and `AudioRecorder` allows haptics while recording (custom recorders can do the same).
- During hands-free recording the field row is replaced rather than hidden underneath, so neither touches nor VoiceOver reach the hidden text view.
- Glass is drawn behind the field: wrapping the text view in `glassEffect` made SwiftUI re-host it while focused and hang.

## 0.1.0 — 2026-12-17

First release.

### Editing engine (`ComposerCore`)
- Document model: a flat list of paragraphs with their enclosing blocks, and a single UTF-16 index space shared with the text view.
- Inline formats (bold, italic, underline, strikethrough, inline code), lists with nesting and start numbers, quotes and code blocks.
- Toolbar action states (enabled, reversed, disabled) with exclusion rules, e.g. inline code disables the other inline formats.
- Undo and redo, grouped by word and by deletion run.
- HTML import and export (editor and message flavours) with a built-in forgiving parser.
- Markdown import and export (editor and message flavours) using swift-markdown.
- Links: create, edit text and URL together, remove; URL normalisation.
- Mentions of users, rooms and `@room`; `MentionsState` for `m.mentions`; Matrix permalink parsing and a pluggable `MentionDetector`.
- Suggestions for `@`, `#`, `/`, `:` and custom prefixes; slash-command completion.
- Rich content insertion (paste) and document slicing (copy).

### iOS composer (`SwiftlyComposer`)
- `ComposerView` (SwiftUI) and `ComposerViewModel` (`@Observable`), with content-driven sizing, placeholder and focus control.
- TextKit 2 text view drawing list markers, quote bars and code backgrounds without inserting characters.
- `ComposerStyle`, `BlockStyle` and pill mentions through `MentionRenderer`; light and dark mode.
- Key commands (Return to send), ⌘B/⌘I/⌘U, undo/redo through the model, rich HTML paste, copy and cut as HTML, and a paste handler for files.
- Markdown editing mode.
- Native typing: autocorrection, predictions, dictation and IME composition sync to the model once committed.
- Right-to-left paragraphs with mirrored decorations.

### Project
- Example app with toolbar, suggestions and link editor, plus UI tests.
- Snapshot tests with reference images for iOS 18 and iOS 27.
- DocC documentation and GitHub Actions CI.

### Known limitations
- Markdown cannot express empty paragraphs or whitespace at the edges of formatted text.
- On iOS 27, typing in a right-to-left paragraph restyles it once per keystroke, because iOS resets its writing direction.

