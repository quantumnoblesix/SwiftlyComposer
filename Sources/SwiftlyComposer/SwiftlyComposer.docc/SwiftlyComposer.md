# ``SwiftlyComposer``

A rich-text message composer for iOS, in SwiftUI.

## Overview

`SwiftlyComposer` puts the `ComposerCore` editing engine behind SwiftUI views. ``ComposerBar``
is a complete message bar: a Liquid Glass field with reply and edit banners, an attachment
menu, the send button, a formatting toolbar, suggestions for mentions, commands and emoji, and
voice messages. ``ComposerView`` is the bare text view for custom layouts.

Typing goes through UIKit natively, so autocorrection, predictions, dictation and IME input
behave as in any text view; Markdown shortcuts such as `**bold**` or `- ` format as you type.

```swift
@State private var composer = ComposerViewModel()

var body: some View {
    ComposerBar(viewModel: composer, placeholder: "Message") { message in
        send(message)
    }
}
```

## Topics

### Essentials

- <doc:GettingStarted>
- ``ComposerBar``
- ``ComposerViewModel``
- ``ComposerView``

### Messages, replies and drafts

- ``ComposerMessage``
- ``ComposerMode``
- ``ComposerReply``
- ``ComposerEdit``
- ``ComposerDraft``
- ``ComposerSendDetails``
- ``ComposerDelivery``
- ``ReturnKeyBehavior``

### Bar components

- ``ComposerSendButton``
- ``ComposerFormattingToolbar``
- ``ComposerLinkEditor``
- ``ComposerReplyBanner``
- ``ComposerEditBanner``
- ``ComposerSuggestionList``
- ``ComposerSuggestionItem``
- ``ComposerAccessoryPlacement``
- ``ComposerAccessoryVisibility``
- ``ComposerFieldButton``
- ``ComposerCircleButton``
- ``ComposerLeadingButton``
- ``ComposerExpandHandleVisibility``
- ``ComposerAttachmentAction``
- ``ComposerAttachment``
- ``ComposerSendOption``
- ``ComposerSendMenu``
- ``ComposerScheduleSheet``
- ``ComposerSchedulePreset``

### Attachments

- ``ComposerAttachmentQueue``
- ``ComposerAttachmentTray``
- ``ComposerAttachmentRefusal``
- ``ComposerInsertedImage``

### Link previews

- ``ComposerLinkPreview``
- ``ComposerLinkPreviewProvider``
- ``SystemLinkPreviewProvider``
- ``ComposerLinkPreviewModel``
- ``ComposerLinkPreviewCard``

### Voice messages

- ``VoiceMessage``
- ``VoiceMessageRecorder``
- ``AudioRecorder``
- ``VoiceRecordingGesture``
- ``VoiceRecordingState``
- ``VoiceRecordingError``
- ``VoiceRecordButtonState``
- ``VoiceWaveformView``
- ``VoiceWaveformStyle``
- ``VoiceWaveformRenderer``
- ``VoiceWaveformRenderContext``
- ``VoiceWaveformContext``
- ``VoiceTranscribing``
- ``OnDeviceVoiceTranscriber``
- ``VoiceTranscriptionState``
- ``VoiceTranscriptionError``

### Appearance

- ``ComposerTheme``
- ``ComposerSurface``
- ``ComposerBarStyle``
- ``ComposerStrings``
- ``ComposerAttachmentStrings``
- ``ComposerLinkPreviewStrings``
- ``ComposerSendOptionStrings``
- ``VoiceTranscriptionStrings``
- ``ComposerStyle``
- ``BlockStyle``
- ``MentionRenderer``
- ``PillMentionRenderer``
- ``CustomEmojiRenderer``
- ``ImageCustomEmojiRenderer``

### Input

- ``ComposerKeyCommand``
- ``ComposerTextView``
