# SwiftlyComposer — Roadmap

Goal: an open-source, pure-Swift rich-text composer with everything a production chat app needs.

## Architecture

The model renders straight to `NSAttributedString`, in one index space:

| Layer | Target | Responsibility |
|---|---|---|
| Model | `ComposerCore` (pure Swift, no UIKit, runs on Linux too) | Document tree, selection, operations, action states, suggestions, undo/redo, HTML/Markdown import & export |
| Rendering | `ComposerRendering` | Model → `NSAttributedString` directly (no HTML round-trip); incremental updates for edited blocks only |
| UI | `SwiftlyComposer` | TextKit 2 `UITextView` wrapper, SwiftUI view, view model, sizing, IME reconciliation, keyboard and paste |
| Example | `Example/` | SwiftUI demo app with toolbar, suggestions, link editor and pills |

Design rules:
- One index space: model offsets are UTF-16 offsets into the rendered string. List markers and block
  decorations are drawn, not inserted as characters.
- Every operation returns a `ComposerUpdate` (text change, action states, suggestion, link action).
- Undo with coalescing: typing runs are grouped, and formatting changes are one step each.
- No `fatalError` in the engine. Errors are values, so bad input never crashes the app.

## Feature checklist

### M1 — Core model (`ComposerCore`) ✅
- [x] Document model: a flat list of paragraphs, each with its enclosing blocks (quote, list item, code block) and inline content (styled text, line break, mention)
- [x] Selection (cursor and range) with UTF-16 offsets
- [x] Text ops: replace text, backspace, delete, enter, line break (Enter in an empty list item or block exits it; Backspace at a block start leaves or outdents it)
- [x] Inline formats: bold, italic, underline, strikethrough, inline code (toggled formats are pending at a cursor and wrap/unwrap a selection)
- [x] Block formats: ordered/unordered list, indent/unindent (nested lists), quote, code block
- [x] Action states per action: `enabled` / `reversed` / `disabled`, including exclusion rules (inline code disables other inline formats; a code block disables inline formats, lists and quote)
- [x] Undo/redo grouped by word and by deletion run; setting content resets history
- [x] Plain-text export
- [x] Debug markup notation for tests (`> - he<b>{llo}|</b>`)

### M2 — Interchange ✅
- [x] Ordered list `start` number
- [x] HTML import with a forgiving built-in parser: `p`/`div`/headings, `br`, `strong/b`, `em/i`, `u/ins`, `del/s/strike`, `code`, `pre[>code]`, `blockquote`, `ol[start]/ul/li`, `a[href]`, mentions (`a[data-mention-type]`), character references. It skips `script`/`style` and `mx-reply` fallbacks.
- [x] Editor HTML (round-trips) and **message HTML** export (top-level paragraphs become `<br />`, mentions become permalinks, and @room is plain text)
- [x] Markdown import ([swift-markdown](https://github.com/swiftlang/swift-markdown)) and export (CommonMark + `~~strike~~` + `<u>`), plus a message-markdown variant
- [x] `ComposerContent(markdown:html:)` for sending

Known limits: Markdown can't express empty paragraphs or whitespace at the edges of formatted text, so both are lost on a Markdown round trip. Bare URLs stay plain text. Several paragraphs inside one HTML `<li>` import as separate items.

### M3 — Links, mentions, suggestions ✅
- [x] `LinkAction`: `createWithText` / `create` / `edit(url:)` / `disabled`, plus a `.link` toolbar action state
- [x] `setLink(_:)`, `setLink(_:text:)` (edits a link's text and URL together), `removeLinks()`, URL normalisation (`https://`, `mailto:`, keeps `matrix:` and other schemes)
- [x] Atomic mention nodes (user, room, @room) followed by a space (one already there is reused), inserted in place of the typed suggestion. In code blocks the display text is inserted instead.
- [x] `MentionsState` (user IDs, room IDs, room aliases, `hasAtRoomMention`) for `m.mentions`
- [x] `MatrixPermalink` (`matrix.to` and `matrix:` URIs, event links) and a pluggable `MentionDetector`; HTML/Markdown import turns detected links into mentions
- [x] Suggestion detection: `@`, `#`, `/` (only at offset 0), `:` (emoji), and custom prefixes (longest match wins). It's skipped for selections, inside code and links. Every `ComposerUpdate` carries the current suggestion and link action.
- [x] `replaceText(of:with:appendSpace:)`, `setCommand(_:)`, `isComposingCommand` (to turn autocorrection off)

### M4 — UIKit/SwiftUI layer ✅
- [x] `ComposerTextView` (TextKit 2): list markers, quote side bars and code-block backgrounds are drawn by a custom layout fragment, never inserted as characters. An empty last paragraph (e.g. a new list item) gets its marker from an overlay view.
- [x] `ComposerView` (SwiftUI) + `ComposerViewModel` (`@Observable`): action states, link action, suggestion, `isEmpty`, `isFocused`, `content`, `mentionsState`, and every model command
- [x] Placeholder (also used as the accessibility label) and host-controlled focus (`focus()` / `unfocus()`)
- [x] Sizing: `minHeight`, `maxCompressedHeight`, `maxExpandedHeight`, `isMaximised`, through `sizeThatFits` only (no published `idealHeight`)
- [x] Plain-text mode toggle (Markdown ↔ model). Mentions show as Markdown links while editing Markdown and become pills again when switching back.
- [x] Styling: `ComposerStyle` (fonts, text/link/marker colours, inline code, `BlockStyle` for code and quote, list indent), light and dark mode
- [x] Mention rendering hook: `MentionRenderer` returns an attachment; `PillMentionRenderer` draws rounded pills
- [x] Key commands (`ComposerKeyCommand`, `.enter` for send); ⌘B / ⌘I / ⌘U and the edit menu's format items go to the model
- [x] Paste: a `pasteHandler` for images, videos and files, **rich HTML paste**, and copy/cut that put HTML and plain text on the pasteboard
- [x] Undo/redo (⌘Z, shake) go to the model's history
- [x] Autocorrection off while composing a `/command`
- [x] Sync design: UIKit applies typing, autocorrection, dictation and IME input natively; committed changes are replayed on the model, which restyles in place. Return and paragraph-joining Backspace go to the model.

### M5 — System-keyboard robustness ✅
- [x] Marked text / IME (CJK): the model waits until composition is committed (by `unmarkText` or inserted text), and commands commit it first
- [x] Dictation: syncing pauses while the dictation placeholder is shown
- [x] Predictive text, inline predictions, autocorrection and spell checking: typing restyles only the runs whose attributes differ (usually none), so the keyboard's state isn't reset; mention pills are cached for the same reason
- [x] Double-space → ". " and accepted predictions are replayed like any other replacement, keeping formatting
- [x] Ambiguous edits (a character typed next to the same character) are placed at the cursor, so they get the right formatting
- [x] Typing at the end of a link never extends it; the model, not UIKit, decides
- [x] The keyboard is told about programmatic text changes, so predictions restart after sending or clearing
- [x] Right-to-left: each paragraph takes the direction of its first strong letter (an empty one continues the previous paragraph); markers, quote bars and code backgrounds are mirrored

### M6 — Quality and release ✅
- [x] Model test suite using a compact selection DSL (e.g. `<b>he{llo</b> wor}|ld`)
- [x] UIKit sync tests on the iOS Simulator (`SwiftlyComposerTests`)
- [x] Snapshot tests compared against reference images for iOS 18 and iOS 27 (`__Snapshots__`)
- [x] XCUITests for typing flows in the example app (formatting, lists with Return, mentions, undo)
- [x] Example app (`Example/`, generated with XcodeGen)
- [x] DocC documentation for both modules
- [x] GitHub Actions CI: engine tests on macOS and Linux, iOS tests, UI tests, documentation
- [x] SemVer releases with git-flow; first release 0.1.0

### M7 — Chat-app composer bar
Goal: everything a production chat app needs around the editor — attachments, replies and edits, suggestions, voice messages, theming.

- [x] Auto formatting while typing: `- ` / `1. ` / `> ` / ```` ``` ```` blocks and `**bold**`, `*italic*`, `~~strike~~`, `` `code` `` inline, each switchable (`AutoFormatting`); undo restores the Markdown
- [x] "Format" submenu in the selection edit menu (bold, italic, underline, strikethrough, code)
- [x] `ComposerTheme`: brand colours, app fonts (Dynamic Type aware), icons, metrics, strings, mention pill style (capsule or bold text); iOS 26 Liquid Glass with a material fallback
- [x] `ComposerBar`: glass field, "+" attachment menu (left of the field or inside it, custom label), custom or themed send button, formatting toolbar toggle, reply and edit banners, suggestion list, character limit counter, Return key behaviour (`.newline` / `.send`), Escape to cancel, drafts
- [x] Voice messages: tap to record, live waveform and timer, preview with playback and scrubbing, cancel; built-in AVFoundation recorder behind `VoiceMessageRecorder` so apps can plug in Ogg/Opus
- [x] Hold to record (slide to cancel, slide up to lock), animated microphone/send morph, six waveform styles and a custom waveform hook
- [x] Example app on `ComposerBar` with a simulated microphone, UI tests, snapshots, docs
- [x] Follow the app's tint and SwiftUI font (iOS 26+), app-wide `ComposerTheme.default`
- [x] "+" button: default, hidden or replaced; built-in Photos / Camera / Files / Text formatting actions, renamable, reorderable, plus custom actions
- [x] Accessory buttons inside the field and beside the send button, always or while empty
- [x] Replaceable microphone look (`recordButton`) alongside the replaceable send button
- [x] WhatsApp-style recording: hands-free capsule with delete / pause / send, pause to listen and resume into the same message, tall lock capsule, recording-capsule accessory, custom waveform renderers
- [x] `.unified` bar style: one glass capsule with flat buttons and field inside
- [x] Suggestion provider (the bar shows the list and completes mentions, @room, commands, emoji) and a top accessory view

### M8 — Richer messages
- [x] Attachment tray: thumbnails, retry, limits, location removal, one send with a caption (`ComposerAttachmentQueue`)
- [x] Suggestion list driven from the keyboard (arrows, Tab, Return, Escape); ⌘K and pasting a URL over text make links
- [x] Headings, spoilers and custom emoji in the engine, HTML, Markdown and the field
- [x] Writing Tools as one undo step, with mentions, code, links and spoilers left alone; Genmoji and stickers handed to the app
- [x] Link previews (off until the app chooses a provider), send silently or later, on-device voice transcription
- [x] Reduce Motion, 44-point toolbar buttons and suggestion rows that follow Dynamic Type

## Next
- [ ] Run CI on GitHub and fix what it finds (the Linux job hasn't run yet)
- [ ] Device testing: Japanese/Chinese keyboards, dictation, Writing Tools, Genmoji, calls and Bluetooth microphones while recording, transcription on iOS 18
- [ ] Keep right-to-left paragraphs from restyling per keystroke on iOS 27
