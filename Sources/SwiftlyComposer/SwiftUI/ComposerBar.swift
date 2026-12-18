#if canImport(UIKit)
import SwiftUI

/// A complete message bar: the composer in a field with reply and edit
/// banners, an attachment menu, the send button, the formatting toolbar and
/// suggestions.
///
/// ```swift
/// ComposerBar(viewModel: composer, placeholder: "Message") { message in
///     send(message)
/// }
/// .attachmentMenu {
///     Button("Photo Library", systemImage: "photo") { showPhotos = true }
/// }
/// .suggestions { suggestion in
///     ComposerSuggestionList(items: members(matching: suggestion.text), theme: composer.theme) { item in
///         composer.insertMention(mention(for: item), replacing: suggestion)
///     }
/// }
/// ```
public struct ComposerBar: View {
    private let viewModel: ComposerViewModel
    private let placeholder: String
    private let keyCommands: [ComposerKeyCommand]
    private let pasteHandler: (([NSItemProvider]) -> Void)?
    private let onSend: (ComposerMessage) -> Void

    private var attachmentMenu: (() -> AnyView)?
    private var attachmentPlacement: ComposerAccessoryPlacement = .leading
    private var attachmentLabel: ((ComposerAccessoryPlacement) -> AnyView)?
    private var suggestions: ((SuggestionPattern) -> AnyView)?
    private var header: ((ComposerMode) -> AnyView)?
    private var customSendButton: ((ComposerSendButton.Configuration) -> AnyView)?
    private var showsFormattingToggle = true
    private var customWaveform: ((VoiceWaveformContext) -> AnyView)?

    /// - Parameters:
    ///   - viewModel: The composer's state and commands.
    ///   - placeholder: Shown while the composer is empty; also its accessibility label.
    ///   - keyCommands: Extra hardware-keyboard shortcuts.
    ///   - pasteHandler: Receives pasted images, videos and files.
    ///   - onSend: Receives each message; the composer is emptied after it.
    public init(
        viewModel: ComposerViewModel,
        placeholder: String = "",
        keyCommands: [ComposerKeyCommand] = [],
        pasteHandler: (([NSItemProvider]) -> Void)? = nil,
        onSend: @escaping (ComposerMessage) -> Void
    ) {
        self.viewModel = viewModel
        self.placeholder = placeholder
        self.keyCommands = keyCommands
        self.pasteHandler = pasteHandler
        self.onSend = onSend
    }

    // MARK: - Customisation

    /// Items of the "+" menu, e.g. photo library, camera, file, location, poll.
    public func attachmentMenu<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> ComposerBar {
        var bar = self
        bar.attachmentMenu = { AnyView(content()) }
        return bar
    }

    /// Where the "+" button goes and, optionally, what it looks like.
    ///
    /// ```swift
    /// .attachmentButton(placement: .insideField(.trailing)) { _ in
    ///     Image(systemName: "paperclip")
    /// }
    /// ```
    /// The same placement is used by the "Text formatting" button when there is no attachment menu.
    public func attachmentButton(placement: ComposerAccessoryPlacement) -> ComposerBar {
        var bar = self
        bar.attachmentPlacement = placement
        return bar
    }

    /// Where the "+" button goes and its label; the label receives the placement.
    public func attachmentButton<Label: View>(
        placement: ComposerAccessoryPlacement,
        @ViewBuilder label: @escaping (ComposerAccessoryPlacement) -> Label
    ) -> ComposerBar {
        var bar = self
        bar.attachmentPlacement = placement
        bar.attachmentLabel = { AnyView(label($0)) }
        return bar
    }

    /// What to show above the bar while a suggestion is typed, typically a ``ComposerSuggestionList``.
    public func suggestions<Content: View>(@ViewBuilder _ content: @escaping (SuggestionPattern) -> Content) -> ComposerBar {
        var bar = self
        bar.suggestions = { AnyView(content($0)) }
        return bar
    }

    /// Replaces the reply and edit banners, e.g. with a reply preview that shows media.
    public func header<Content: View>(@ViewBuilder _ content: @escaping (ComposerMode) -> Content) -> ComposerBar {
        var bar = self
        bar.header = { AnyView(content($0)) }
        return bar
    }

    /// Replaces the send button.
    public func sendButton<Content: View>(@ViewBuilder _ content: @escaping (ComposerSendButton.Configuration) -> Content) -> ComposerBar {
        var bar = self
        bar.customSendButton = { AnyView(content($0)) }
        return bar
    }

    /// Draws voice-message waveforms with your own view instead of ``ComposerTheme/waveform``.
    public func voiceWaveform<Content: View>(@ViewBuilder _ content: @escaping (VoiceWaveformContext) -> Content) -> ComposerBar {
        var bar = self
        bar.customWaveform = { AnyView(content($0)) }
        return bar
    }

    /// Shows or hides the "Text formatting" toggle (in the "+" menu, or as its own button).
    public func formattingToggle(_ isShown: Bool) -> ComposerBar {
        var bar = self
        bar.showsFormattingToggle = isShown
        return bar
    }

    // MARK: - Body

    public var body: some View {
        let theme = viewModel.resolvedTheme
        VStack(spacing: theme.metrics.spacing) {
                if let suggestion = viewModel.suggestion, let suggestions {
                    suggestions(suggestion)
                }
                HStack(alignment: .bottom, spacing: theme.metrics.spacing) {
                    if viewModel.voiceState != .idle, !isHoldingToRecord {
                        Button { viewModel.deleteVoiceRecording() } label: {
                            CircleIcon(image: theme.icons.deleteRecording, theme: theme, tint: theme.colors.destructive)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(theme.strings.deleteRecording)
                    } else if attachmentPlacement == .leading {
                        accessoryButton(theme: theme)
                    }
                    field(theme: theme)
                    trailingButton(theme: theme)
                }
                if viewModel.isFormattingToolbarVisible, !viewModel.isPlainTextMode {
                    ComposerFormattingToolbar(viewModel: viewModel) {
                        viewModel.isFormattingToolbarVisible = false
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
        }
        .padding(theme.metrics.barPadding)
        .background {
            if let background = theme.colors.barBackground {
                background.ignoresSafeArea()
            }
        }
        .animation(.easeOut(duration: 0.2), value: viewModel.isFormattingToolbarVisible)
        .animation(.easeOut(duration: 0.2), value: viewModel.mode)
        .animation(.spring(response: 0.32, dampingFraction: 0.62), value: trailingKind)
        .animation(.easeOut(duration: 0.15), value: viewModel.voiceState)
        .onAppear { viewModel.onSend = onSend }
        .alert(
            theme.strings.recordVoice,
            isPresented: Binding(get: { viewModel.voiceError != nil }, set: { if !$0 { viewModel.voiceError = nil } })
        ) {
            Button(theme.strings.cancel, role: .cancel) {}
        } message: {
            Text(viewModel.voiceError == .permissionDenied ? theme.strings.microphoneDenied : "")
        }
    }

    // MARK: - Parts

    private var showsToggle: Bool {
        showsFormattingToggle && !viewModel.isPlainTextMode
    }

    private func toggleFormatting() {
        viewModel.isFormattingToolbarVisible.toggle()
    }

    /// The "+" menu, or the formatting toggle when there is no menu.
    @ViewBuilder
    private func accessoryButton(theme: ComposerTheme) -> some View {
        if let attachmentMenu {
            Menu {
                attachmentMenu()
                if showsToggle {
                    Divider()
                    Button(theme.strings.formatting, systemImage: "textformat", action: toggleFormatting)
                }
            } label: {
                accessoryLabel(theme.icons.attach, theme: theme)
            }
            .accessibilityLabel(theme.strings.attach)
        } else if showsToggle {
            Button(action: toggleFormatting) {
                accessoryLabel(theme.icons.formatting, theme: theme)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(theme.strings.formatting)
            .accessibilityAddTraits(viewModel.isFormattingToolbarVisible ? .isSelected : [])
        }
    }

    @ViewBuilder
    private func accessoryLabel(_ image: Image, theme: ComposerTheme) -> some View {
        if let attachmentLabel {
            attachmentLabel(attachmentPlacement)
        } else if attachmentPlacement == .leading {
            CircleIcon(image: image, theme: theme)
        } else {
            // Inside the field: a bare icon as tall as a line of text.
            let lineHeight = viewModel.style.font.lineHeight
            image
                .font(.system(size: lineHeight * 0.8, weight: .semibold))
                .foregroundStyle(theme.accentStyle)
                .frame(width: lineHeight + 4, height: lineHeight)
                .contentShape(Rectangle())
        }
    }

    private func field(theme: ComposerTheme) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            headerView(theme: theme)
            if let limit = viewModel.characterLimit {
                let count = viewModel.isPlainTextMode ? viewModel.plainText.count : viewModel.model.characterCount
                if Double(count) >= Double(limit) * 0.9 {
                    Text(String(format: theme.strings.characterCount, count, limit))
                        .font(theme.fonts.caption)
                        .foregroundStyle(count >= limit ? theme.colors.destructive : theme.colors.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            HStack(alignment: .bottom, spacing: 6) {
                if attachmentPlacement == .insideField(.leading) {
                    accessoryButton(theme: theme)
                }
                ComposerView(viewModel: viewModel, placeholder: placeholder, keyCommands: keyCommands, pasteHandler: pasteHandler)
                if attachmentPlacement == .insideField(.trailing) {
                    accessoryButton(theme: theme)
                }
            }
            // The text stays in place (keeping focus and the keyboard) under the voice rows.
            .opacity(viewModel.voiceState == .idle ? 1 : 0)
            .allowsHitTesting(viewModel.voiceState == .idle)
            .overlay(alignment: .bottom) {
                switch viewModel.voiceState {
                case .idle:
                    EmptyView()
                case .recording:
                    VoiceRecordingRow(viewModel: viewModel, customWaveform: customWaveform)
                case .preview(let message):
                    VoicePreviewRow(viewModel: viewModel, message: message, customWaveform: customWaveform)
                }
            }
        }
        .padding(theme.metrics.fieldPadding)
        .composerSurface(theme.surface, in: RoundedRectangle(cornerRadius: theme.metrics.fieldCornerRadius, style: .continuous))
        .overlay {
            if let border = theme.colors.fieldBorder {
                RoundedRectangle(cornerRadius: theme.metrics.fieldCornerRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: 0.5)
            }
        }
    }

    @ViewBuilder
    private func headerView(theme: ComposerTheme) -> some View {
        if viewModel.mode != .newMessage {
            if let header {
                header(viewModel.mode)
            } else {
                switch viewModel.mode {
                case .reply(let reply):
                    ComposerReplyBanner(reply: reply, theme: theme) { viewModel.cancelMode() }
                case .edit:
                    ComposerEditBanner(theme: theme) { viewModel.cancelMode() }
                case .newMessage:
                    EmptyView()
                }
            }
        }
    }

    /// Recording by holding the microphone, before it is locked.
    private var isHoldingToRecord: Bool {
        viewModel.voiceRecordingGesture == .hold && viewModel.voiceState == .recording && !viewModel.isVoiceRecordingLocked
    }

    private enum TrailingKind: Hashable {
        case holdMicrophone, tapMicrophone, stop, send
    }

    /// Which button the trailing slot shows; changes animate as a morph.
    private var trailingKind: TrailingKind {
        let isEditing = if case .edit = viewModel.mode { true } else { false }
        let offersMicrophone = viewModel.hasVoiceRecorder && !viewModel.canSend && !isEditing && !viewModel.isPlainTextMode
        switch viewModel.voiceState {
        case .idle where offersMicrophone:
            return viewModel.voiceRecordingGesture == .hold ? .holdMicrophone : .tapMicrophone
        case .recording where viewModel.voiceRecordingGesture == .hold:
            return viewModel.isVoiceRecordingLocked ? .send : .holdMicrophone
        case .recording:
            return .stop
        default:
            return .send
        }
    }

    @ViewBuilder
    private func trailingButton(theme: ComposerTheme) -> some View {
        let morph = AnyTransition.scale(scale: 0.3).combined(with: .opacity)
        switch trailingKind {
        case .holdMicrophone:
            // One view for the whole hold, so the gesture survives recording starting.
            VoiceHoldButton(viewModel: viewModel)
                .transition(morph)
        case .tapMicrophone:
            Button {
                Task { await viewModel.startVoiceRecording() }
            } label: {
                CircleIcon(image: theme.icons.voice, theme: theme)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(theme.strings.recordVoice)
            .transition(morph)
        case .stop:
            Button {
                Task { await viewModel.stopVoiceRecording() }
            } label: {
                CircleIcon(image: theme.icons.stopRecording, theme: theme, tint: theme.colors.destructive)
                    .background {
                        Circle()
                            .fill(theme.colors.destructive.opacity(0.18))
                            .scaleEffect(1 + CGFloat(viewModel.voiceLevels.last ?? 0) * 0.5)
                            .animation(.easeOut(duration: 0.12), value: viewModel.voiceLevels.last)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(theme.strings.stopRecording)
            .transition(morph)
        case .send:
            let isEditing = if case .edit = viewModel.mode { true } else { false }
            let isRecordingLocked = viewModel.voiceState == .recording
            let isPreview = if case .preview = viewModel.voiceState { true } else { false }
            let configuration = ComposerSendButton.Configuration(
                isEnabled: isRecordingLocked || isPreview || viewModel.canSend || (isEditing && viewModel.isSendingAllowed),
                isEditing: isEditing,
                send: {
                    if isRecordingLocked {
                        Task { await viewModel.stopAndSendVoiceRecording() }
                    } else {
                        viewModel.send()
                    }
                }
            )
            Group {
                if let customSendButton {
                    customSendButton(configuration)
                } else {
                    ComposerSendButton(configuration: configuration, theme: theme)
                }
            }
            .transition(morph)
        }
    }
}

/// Where an accessory button such as "+" sits.
public enum ComposerAccessoryPlacement: Hashable, Sendable {
    public enum Edge: Hashable, Sendable {
        case leading
        case trailing
    }

    /// A round button before the field.
    case leading
    /// A small icon inside the field, before or after the text.
    case insideField(Edge)
}

/// A round button icon on the theme's surface.
struct CircleIcon: View {
    let image: Image
    let theme: ComposerTheme
    var tint: Color?

    var body: some View {
        let size = theme.metrics.buttonSize
        image
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(tint.map { AnyShapeStyle($0) } ?? theme.accentStyle)
            .frame(width: size, height: size)
            .composerSurface(theme.surface, in: Circle(), interactive: true)
            .contentShape(Circle())
    }
}
#endif
