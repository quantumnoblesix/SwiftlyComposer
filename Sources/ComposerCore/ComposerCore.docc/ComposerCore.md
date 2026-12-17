# ``ComposerCore``

The platform-independent editing engine of a rich-text message composer.

## Overview

`ComposerCore` holds a message as a ``Document``, edits it through ``ComposerModel``, and
converts it to and from HTML and Markdown. It has no UIKit dependency, so it runs and is tested
anywhere Swift runs; the `SwiftlyComposer` module builds the iOS composer view on top of it.

```swift
var composer = ComposerModel()
composer.replaceText("Hello")
composer.select(TextRange(start: 0, end: 5))
composer.apply(.bold)

composer.actionStates[.bold]   // .reversed
composer.content.html          // "<strong>Hello</strong>"
```

Every mutating call returns a ``ComposerUpdate`` describing what changed: the text to show,
the state of every toolbar action, what a link button should offer, and the suggestion being
typed.

## Topics

### Essentials

- <doc:Architecture>
- ``ComposerModel``
- ``ComposerUpdate``
- ``ComposerAction``
- ``ActionState``

### Document model

- ``Document``
- ``Paragraph``
- ``BlockContainer``
- ``ListStyle``
- ``Inline``
- ``InlineFormat``
- ``TextStyle``
- ``Mention``
- ``TextRange``

### Sending

- ``ComposerContent``
- ``MentionsState``

### Links

- ``LinkAction``

### Mentions and suggestions

- ``SuggestionPattern``
- ``SuggestionKey``
- ``MentionDetector``
- ``MatrixMentionDetector``
- ``MatrixPermalink``
