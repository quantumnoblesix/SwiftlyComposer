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

### M4 — UIKit/SwiftUI layer
- [ ] `ComposerTextView` (TextKit 2) with custom-drawn quote and code-block backgrounds and side bars
- [ ] `ComposerView` (SwiftUI) + `ComposerViewModel` (`@Observable`)
- [ ] Placeholder (also used as the accessibility label) and host-controlled focus
- [ ] Sizing: `minHeight`, `maxCompressedHeight`, `maxExpandedHeight`, `isMaximised`, and `sizeThatFits` only (no published `idealHeight`)
- [ ] Plain-text mode toggle (markdown ↔ model), keeping pills intact
- [ ] Styling: `ComposerStyle` (text and link colours, fonts, `BlockStyle` for code and quote)
- [ ] Mention rendering hook: `MentionRenderer` returns an attributed replacement or attachment pill
- [ ] Key commands (`ComposerKeyCommand`, `.enter` for send), with default ⌘B / ⌘I / ⌘U shortcuts
- [ ] Paste: an attachment `PasteHandler` for images and files, plus **rich HTML paste**
- [ ] Autocorrection off while composing a `/command`

### M5 — System-keyboard robustness
- [ ] Marked text / IME (CJK) reconciliation between text view and model
- [ ] Dictation, predictive text, inline predictions, double-space → ". "
- [ ] Spellcheck/autocorrect working on formatted text
- [ ] Stop iOS from extending links while typing at a link boundary
- [ ] RTL and per-paragraph writing direction

### M6 — Quality and release
- [x] Model test suite using a compact selection DSL (e.g. `<b>he{llo</b> wor}|ld`)
- [ ] Snapshot tests for rendering, and XCUITests for typing flows
- [ ] Example app
- [ ] DocC documentation, CI (GitHub Actions), SemVer releases
