# Architecture

How the engine represents a message and keeps edits predictable.

## One index space

Every offset in the engine is a UTF-16 offset into ``Document/renderedText``, the exact text a
text view shows. Paragraphs are separated by one `"\n"`, a line break is one
``Inline/lineBreakCharacter`` and a mention is one ``Inline/attachmentCharacter``. List markers,
quote bars and code backgrounds are never characters: the UI draws them. A selection in the
text view is therefore a selection in the model, with no translation in between.

## A flat list of paragraphs

A ``Document`` is a flat list of ``Paragraph``s. Each paragraph lists the blocks that enclose
it, outermost first, in ``Paragraph/containers``:

| Containers | Meaning |
|---|---|
| `[]` | A plain paragraph |
| `[.list(.unordered)]` | A bullet item |
| `[.list(.ordered), .list(.unordered)]` | A bullet item nested in a numbered item |
| `[.quote, .list(.unordered)]` | A bullet item inside a quote |
| `[.codeBlock()]` | One line of a code block |
| `[.codeBlock(language: "swift")]` | One line of a code block with a language |

Consecutive paragraphs with the same containers form one block, so neighbouring code lines with
different languages are separate code blocks. This makes Enter, Backspace, indenting and joining
paragraphs simple operations on a list, while HTML and Markdown export rebuild the nested tree.

## Updates

Mutating calls on ``ComposerModel`` return a ``ComposerUpdate``. Its
``ComposerUpdate/textUpdate`` is `.keep`, `.select(_:)` or `.replaceAll(_:selection:)`, and it
always carries the action states, the ``LinkAction`` and the current ``SuggestionPattern``, so
a UI can refresh its toolbar and suggestion list from one value.

## Undo

The model records snapshots of the document and selection. Characters typed at the cursor are
grouped by word, consecutive deletions are grouped, and every other change is its own step.
Setting new content clears the history.

## Interchange

HTML is read by a forgiving built-in parser and written in two flavours: editor HTML, which
reads back unchanged, and message HTML for a Matrix `formatted_body`. Markdown is read with
[swift-markdown](https://github.com/swiftlang/swift-markdown); a single newline starts a new
paragraph, as in a chat composer. A code block's language is the `language-…` class of its `code`
or `pre` element in HTML, and the first word after the opening fence in Markdown. Links that a
``MentionDetector`` recognises become mentions on import.
