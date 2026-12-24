#if canImport(UIKit)
import PhotosUI
import SwiftUI

/// A complete message bar: the composer in a field with reply and edit
/// banners, the "+" menu, the send button, the formatting toolbar and
/// suggestions.
///
/// ```swift
/// ComposerBar(viewModel: composer, placeholder: "Message") { message in
///     send(message)
/// }
/// .onAttachments { attachments in upload(attachments) }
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
    private var onSendVoiceMessage: ((VoiceMessage, ComposerMode) async throws -> Void)?
    private var onEditLastMessage: (() -> Void)?

    private var attachmentMenu: (() -> AnyView)?
    private var leadingButtonKind: ComposerLeadingButton = .menu
    private var customLeadingButton: (() -> AnyView)?
    private var attachmentActions = ComposerAttachmentAction.defaults
    private var onAttachments: (([ComposerAttachment]) -> Void)?
    private var attachmentPlacement: ComposerAccessoryPlacement = .leading
    private var attachmentLabel: ((ComposerAccessoryPlacement) -> AnyView)?
    private var suggestions: ((SuggestionPattern) -> AnyView)?
    private var suggestionProvider: ((SuggestionPattern) async -> [ComposerSuggestionItem])?
    private var topAccessory: (() -> AnyView)?
    private var header: ((ComposerMode) -> AnyView)?
    private var customSendButton: ((ComposerSendButton.Configuration) -> AnyView)?
    private var customRecordButton: ((VoiceRecordButtonState) -> AnyView)?
    private var showsFormattingToggle = true
    private var expandHandleVisibility: ComposerExpandHandleVisibility = .hidden
    private var customWaveform: ((VoiceWaveformContext) -> AnyView)?
    private var voiceRecordingAccessory: (() -> AnyView)?
    private var fieldAccessories: [ComposerAccessoryPlacement.Edge: Accessory] = [:]
    private var trailingAccessory: Accessory?

    private struct Accessory {
        let visibility: ComposerAccessoryVisibility
        let content: () -> AnyView
    }

    @Environment(\.openURL) private var openURL
    @State private var suggestionItems: [ComposerSuggestionItem] = []
    /// Lets the field turn into the recording capsule, "+" into delete and the microphone into send.
    @Namespace private var morph
    /// The text's width while the buttons sit beside it, to tell when it wraps.
    @State private var besideButtonsTextWidth: CGFloat = 0

    @State private var isPhotoPickerPresented = false
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var isFileImporterPresented = false
    @State private var isCameraPresented = false
    @State private var isDropTargeted = false

    /// - Parameters:
    ///   - viewModel: The composer's state and commands.
    ///   - placeholder: Shown while the composer is empty; also its accessibility label.
    ///   - keyCommands: Extra hardware-keyboard shortcuts.
    ///   - pasteHandler: Receives pasted and dropped images, videos and files. Without it
    ///     they are loaded and passed to ``onAttachments(_:)``.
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

    // MARK: - Sending

    /// Sends voice messages with an async handler instead of `onSend`. The recording stays
    /// in the bar with a progress indicator until the handler returns; if it throws, an
    /// alert says so and the recording can be sent again.
    ///
    /// ```swift
    /// .onSendVoiceMessage { voice, mode in try await room.upload(voice, mode) }
    /// ```
    public func onSendVoiceMessage(_ handler: @escaping (VoiceMessage, ComposerMode) async throws -> Void) -> ComposerBar {
        var bar = self
        bar.onSendVoiceMessage = handler
        return bar
    }

    /// Called for Up Arrow on a hardware keyboard while nothing is typed. Start editing the
    /// user's last message with ``ComposerViewModel/startEditing(_:html:)``.
    public func onEditLastMessage(_ handler: @escaping () -> Void) -> ComposerBar {
        var bar = self
        bar.onEditLastMessage = handler
        return bar
    }

    /// Passes the current handlers on each update, so they never act on outdated values.
    private func connectHandlers() {
        viewModel.onSend = onSend
        if let onSendVoiceMessage { viewModel.onSendVoiceMessage = onSendVoiceMessage }
        if let onEditLastMessage { viewModel.onEditLastMessage = onEditLastMessage }
    }

    // MARK: - Customisation

    /// What the "+" button is: the menu (the default) or nothing.
    public func leadingButton(_ kind: ComposerLeadingButton) -> ComposerBar {
        var bar = self
        bar.leadingButtonKind = kind
        bar.customLeadingButton = nil
        return bar
    }

    /// Replaces the "+" button with your own view, placed as ``attachmentButton(placement:)`` says.
    public func leadingButton<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> ComposerBar {
        var bar = self
        bar.customLeadingButton = { AnyView(content()) }
        return bar
    }

    /// The actions of the "+" menu, in order; ``ComposerAttachmentAction/defaults`` unless set.
    /// Remove, reorder or rename the built-in actions and add your own.
    public func attachmentActions(_ actions: [ComposerAttachmentAction]) -> ComposerBar {
        var bar = self
        bar.attachmentActions = actions
        return bar
    }

    /// Receives photos, videos and files picked with the built-in actions, which are
    /// shown only once this is set, and those pasted or dropped on the bar.
    public func onAttachments(_ handler: @escaping ([ComposerAttachment]) -> Void) -> ComposerBar {
        var bar = self
        bar.onAttachments = handler
        return bar
    }

    /// Extra items of the "+" menu, after its actions; any SwiftUI menu content.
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
    /// The same placement is used by the "Text formatting" button when it's the only action.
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

    /// Supplies the rows for what is being typed (`@ali`, `#ra`, `/sh`, `:smi`); the
    /// bar shows them in a ``ComposerSuggestionList`` above the field and completes
    /// the chosen row (a mention pill, `@room`, a command or text).
    ///
    /// ```swift
    /// .suggestionProvider { suggestion in
    ///     switch suggestion.key {
    ///     case .at: await room.members(matching: suggestion.text).map { .user(id: $0.id, displayName: $0.name) }
    ///     case .slash: commands.filter { $0.hasPrefix(suggestion.text) }.map { .command($0) }
    ///     default: []
    ///     }
    /// }
    /// ```
    /// The provider runs again on every keystroke; earlier runs are cancelled.
    public func suggestionProvider(_ provider: @escaping (SuggestionPattern) async -> [ComposerSuggestionItem]) -> ComposerBar {
        var bar = self
        bar.suggestionProvider = provider
        return bar
    }

    /// A view of your own above the bar, such as a reply preview with media, a
    /// link preview or a typing indicator. Show and hide its content as needed.
    public func topAccessory<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> ComposerBar {
        var bar = self
        bar.topAccessory = { AnyView(content()) }
        return bar
    }

    /// A fully custom view above the bar while a suggestion is typed, instead of
    /// ``suggestionProvider(_:)``; typically a ``ComposerSuggestionList``.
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

    /// Replaces the look of the microphone button. The bar still handles
    /// tapping and holding; the view receives whether it's held and the input level.
    ///
    /// ```swift
    /// .recordButton { state in
    ///     Image(systemName: "waveform.circle.fill")
    ///         .font(.system(size: 34))
    ///         .scaleEffect(state.isHolding ? 1.4 + CGFloat(state.level) * 0.3 : 1)
    /// }
    /// ```
    public func recordButton<Content: View>(@ViewBuilder _ content: @escaping (VoiceRecordButtonState) -> Content) -> ComposerBar {
        var bar = self
        bar.customRecordButton = { AnyView(content($0)) }
        return bar
    }

    /// Adds a view at the end of the hands-free recording capsule, such as a
    /// "view once" toggle.
    public func voiceRecordingAccessory<Content: View>(@ViewBuilder _ content: @escaping () -> Content) -> ComposerBar {
        var bar = self
        bar.voiceRecordingAccessory = { AnyView(content()) }
        return bar
    }

    /// Draws voice-message waveforms with your own view instead of ``ComposerTheme/waveform``.
    public func voiceWaveform<Content: View>(@ViewBuilder _ content: @escaping (VoiceWaveformContext) -> Content) -> ComposerBar {
        var bar = self
        bar.customWaveform = { AnyView(content($0)) }
        return bar
    }

    /// Adds a button inside the field, before or after the text, like a
    /// sticker or emoji button. ``ComposerFieldButton`` matches the field's text.
    ///
    /// ```swift
    /// .fieldAccessory(.trailing) {
    ///     ComposerFieldButton(Image(systemName: "face.smiling"), label: "Stickers") { showStickers() }
    /// }
    /// ```
    public func fieldAccessory<Content: View>(
        _ edge: ComposerAccessoryPlacement.Edge = .trailing,
        visibility: ComposerAccessoryVisibility = .always,
        @ViewBuilder _ content: @escaping () -> Content
    ) -> ComposerBar {
        var bar = self
        bar.fieldAccessories[edge] = Accessory(visibility: visibility, content: { AnyView(content()) })
        return bar
    }

    /// Adds buttons after the field, before the send or microphone button,
    /// like a camera button. By default they show only while the field is empty.
    /// ``ComposerCircleButton`` matches the bar's other buttons.
    public func trailingAccessory<Content: View>(
        visibility: ComposerAccessoryVisibility = .whileEmpty,
        @ViewBuilder _ content: @escaping () -> Content
    ) -> ComposerBar {
        var bar = self
        bar.trailingAccessory = Accessory(visibility: visibility, content: { AnyView(content()) })
        return bar
    }

    /// Shows a handle at the top of the field to drag it taller, up to the view model's
    /// `maxExpandedHeight`, or back. Hidden unless set.
    public func expandHandle(_ visibility: ComposerExpandHandleVisibility) -> ComposerBar {
        var bar = self
        bar.expandHandleVisibility = visibility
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
        let _ = connectHandlers()
        let theme = viewModel.resolvedTheme
        VStack(spacing: theme.metrics.spacing) {
                if let suggestion = viewModel.suggestion, let suggestions {
                    suggestions(suggestion)
                } else if let suggestion = viewModel.suggestion, suggestionProvider != nil, !suggestionItems.isEmpty {
                    ComposerSuggestionList(items: suggestionItems, theme: theme) { item in
                        if let completion = item.completion {
                            viewModel.complete(suggestion, with: completion)
                        }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if let topAccessory {
                    topAccessory()
                }
                let isHandsFree = viewModel.isVoiceRecordingHandsFree
                // The microphone is only offered while the field is empty, so
                // hands-free recording can take the field's place.
                if isHandsFree {
                    VStack(spacing: theme.metrics.spacing) {
                        if viewModel.mode != .newMessage {
                            headerView(theme: theme)
                                .disabled(viewModel.isSendingVoiceMessage)
                                .padding(theme.isUnified ? 0 : 6)
                                .composerSurface(theme.partSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        VoiceSessionView(
                            viewModel: viewModel,
                            customWaveform: customWaveform,
                            capsuleAccessory: voiceRecordingAccessory,
                            sendButton: { sendButton(for: $0, theme: theme) },
                            morph: morph
                        )
                    }
                    .composerContainer(theme, morph: morph)
                    // Leaving, the old content clears quickly while the surface morphs back.
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.12))))
                } else {
                    // The field keeps one place in this tree in both arrangements, so its
                    // text view (and the keyboard) survive the switch.
                    let isWide = isTextFullWidth
                    HStack(alignment: .bottom, spacing: theme.metrics.spacing) {
                        if !isWide {
                            leadingButtons(theme: theme)
                        }
                        field(theme: theme, showsAccessories: !isWide)
                        if !isWide {
                            trailingButtons(theme: theme)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        if isWide {
                            // Long text in the shared surface: it takes the full width, and the
                            // buttons line the bottom edge in room kept below the text.
                            HStack(alignment: .bottom, spacing: theme.metrics.spacing) {
                                HStack(alignment: .center, spacing: theme.metrics.spacing) {
                                    leadingButtons(theme: theme)
                                    fieldAccessory(.leading)
                                }
                                Spacer(minLength: 0)
                                HStack(alignment: .center, spacing: theme.metrics.spacing) {
                                    fieldAccessory(.trailing)
                                    if attachmentPlacement == .insideField(.trailing) {
                                        accessoryButton(theme: theme)
                                    }
                                    trailingButtons(theme: theme)
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                    .composerContainer(theme, morph: morph)
                    .onChange(of: isWide, initial: true) {
                        viewModel.setBottomButtonRow(isWide ? theme.metrics.buttonSize - fieldPadding(theme).bottom : 0)
                    }
                    .transition(.opacity)
                }
                if viewModel.isFormattingToolbarVisible, !viewModel.isPlainTextMode {
                    ComposerFormattingToolbar(viewModel: viewModel) {
                        viewModel.isFormattingToolbarVisible = false
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: theme.metrics.fieldCornerRadius, style: .continuous)
                    .strokeBorder(theme.accentStyle, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: AttachmentLoader.dropTypes, delegate: AttachmentDropDelegate(isTargeted: $isDropTargeted, receive: attachmentReceiver))
        .onChange(of: showsExpandHandle) {
            // Without the handle there would be no way back.
            if !showsExpandHandle { viewModel.isMaximised = false }
        }
        .padding(theme.metrics.barPadding)
        .background {
            if let background = theme.colors.barBackground {
                background.ignoresSafeArea()
            }
        }
        // Innermost, so it wins when recording starts: the field morphs into the capsule.
        .animation(.spring(response: 0.46, dampingFraction: 0.84), value: viewModel.isVoiceRecordingHandsFree)
        .animation(.easeOut(duration: 0.2), value: viewModel.isFormattingToolbarVisible)
        .animation(.easeOut(duration: 0.2), value: viewModel.mode)
        .animation(.spring(response: 0.32, dampingFraction: 0.62), value: trailingKind)
        .animation(.easeOut(duration: 0.2), value: viewModel.voiceState)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: viewModel.isEmpty)
        .environment(\.composerTheme, theme)
        .onDisappear {
            // Leaving the screen keeps the recording, but doesn't go on listening.
            if viewModel.voicePlayer.isPlaying { viewModel.voicePlayer.togglePlayback() }
            if viewModel.voiceState == .recording {
                Task { await viewModel.pauseVoiceRecording() }
            }
        }
        .task(id: viewModel.suggestion) {
            guard let suggestionProvider, let suggestion = viewModel.suggestion else {
                suggestionItems = []
                return
            }
            let items = await suggestionProvider(suggestion)
            if !Task.isCancelled { suggestionItems = items }
        }
        .photosPicker(isPresented: $isPhotoPickerPresented, selection: $photoSelection, maxSelectionCount: 10, matching: .any(of: [.images, .videos]))
        .onChange(of: photoSelection) {
            let items = photoSelection
            guard !items.isEmpty else { return }
            photoSelection = []
            Task {
                let attachments = await AttachmentLoader.load(items)
                if !attachments.isEmpty { onAttachments?(attachments) }
            }
        }
        .fileImporter(isPresented: $isFileImporterPresented, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                let attachments = AttachmentLoader.load(urls)
                if !attachments.isEmpty { onAttachments?(attachments) }
            }
        }
        .fullScreenCover(isPresented: $isCameraPresented) {
            CameraPicker { attachment in
                isCameraPresented = false
                if let attachment { onAttachments?([attachment]) }
            }
            .ignoresSafeArea()
        }
        .alert(
            theme.strings.recordVoice,
            isPresented: Binding(get: { viewModel.voiceError != nil }, set: { if !$0 { viewModel.voiceError = nil } })
        ) {
            if viewModel.voiceError == .permissionDenied, let settings = URL(string: UIApplication.openSettingsURLString) {
                Button(theme.strings.openSettings) { openURL(settings) }
            }
            Button(theme.strings.cancel, role: .cancel) {}
        } message: {
            Text(errorMessage(theme.strings))
        }
    }

    // MARK: - Parts

    func errorMessage(_ strings: ComposerStrings) -> String {
        switch viewModel.voiceError {
        case .permissionDenied: strings.microphoneDenied
        case .sendingFailed: strings.sendingVoiceFailed
        case .failed: strings.recordingFailed
        case nil: ""
        }
    }

    /// Takes pasted and dropped files: the app's own handler, or loading them for ``onAttachments(_:)``.
    var attachmentReceiver: (([NSItemProvider]) -> Void)? {
        if let pasteHandler { return pasteHandler }
        guard let onAttachments else { return nil }
        return { providers in
            // Started right away: a drop's data can't be requested later.
            let loading = AttachmentLoader.startLoading(providers)
            Task {
                let attachments = await loading.value
                if !attachments.isEmpty { onAttachments(attachments) }
            }
        }
    }

    var showsExpandHandle: Bool {
        switch expandHandleVisibility {
        case .hidden: false
        case .whileFormatting: viewModel.isFormattingToolbarVisible && !viewModel.isPlainTextMode
        case .always: true
        }
    }

    private var showsToggle: Bool {
        showsFormattingToggle && !viewModel.isPlainTextMode
    }

    private func toggleFormatting() {
        viewModel.isFormattingToolbarVisible.toggle()
    }

    /// The actions the "+" menu can offer right now.
    var visibleActions: [ComposerAttachmentAction] {
        attachmentActions.filter { action in
            switch action.kind {
            case .photoLibrary, .files: onAttachments != nil
            case .camera: onAttachments != nil && CameraPicker.isAvailable
            case .textFormatting: showsToggle
            case .custom: true
            }
        }
    }

    private func perform(_ action: ComposerAttachmentAction) {
        switch action.kind {
        case .photoLibrary: isPhotoPickerPresented = true
        case .camera: isCameraPresented = true
        case .files: isFileImporterPresented = true
        case .textFormatting: toggleFormatting()
        case .custom(let run): run()
        }
    }

    /// The "+" menu, the formatting toggle when that's the only action, or the app's own button.
    @ViewBuilder
    private func accessoryButton(theme: ComposerTheme) -> some View {
        let actions = visibleActions
        if let customLeadingButton {
            customLeadingButton()
        } else if leadingButtonKind == .hidden {
            EmptyView()
        } else if attachmentMenu != nil || actions.contains(where: { if case .textFormatting = $0.kind { false } else { true } }) {
            Menu {
                ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                    if case .textFormatting = action.kind, index > 0 {
                        Divider()
                    }
                    Button(role: action.role) { perform(action) } label: {
                        if let image = action.resolvedImage(theme.icons) {
                            Label { Text(action.resolvedTitle(theme.strings)) } icon: { image }
                        } else {
                            Text(action.resolvedTitle(theme.strings))
                        }
                    }
                }
                if let attachmentMenu {
                    attachmentMenu()
                }
            } label: {
                accessoryLabel(theme.icons.attach, theme: theme)
            }
            .menuOrder(.fixed)
            .accessibilityLabel(theme.strings.attach)
        } else if !actions.isEmpty {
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

    @ViewBuilder
    private func leadingButtons(theme: ComposerTheme) -> some View {
        if attachmentPlacement == .leading, !isHoldingToRecord {
            accessoryButton(theme: theme)
                .composerMorph(.leading, in: morph)
                .transition(.scale(scale: 0.3).combined(with: .opacity))
        } else if isTextFullWidth, attachmentPlacement == .insideField(.leading) {
            accessoryButton(theme: theme)
        }
    }

    @ViewBuilder
    private func trailingButtons(theme: ComposerTheme) -> some View {
        if let trailingAccessory, isTrailingAccessoryShown {
            trailingAccessory.content()
                .transition(.scale(scale: 0.3).combined(with: .opacity))
        }
        trailingButton(theme: theme)
            .composerMorph(.trailing, in: morph)
    }

    /// In the unified style, whether the text would wrap beside the buttons, so it
    /// takes the full width above them instead.
    var isTextFullWidth: Bool {
        guard viewModel.resolvedTheme.isUnified, viewModel.voiceState == .idle, besideButtonsTextWidth > 0 else { return false }
        // Read so the bar re-evaluates as the text grows.
        _ = viewModel.contentHeight
        if viewModel.isMaximised { return true }
        return viewModel.textHeight(forWidth: besideButtonsTextWidth) > viewModel.style.font.lineHeight * 1.7
    }

    private func field(theme: ComposerTheme, showsAccessories: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsExpandHandle, !isHoldingToRecord {
                @Bindable var viewModel = viewModel
                ComposerExpandHandle(
                    isExpanded: $viewModel.isMaximised,
                    drag: $viewModel.expansionDrag,
                    color: theme.colors.secondaryText.opacity(0.5),
                    expandLabel: theme.strings.expand,
                    collapseLabel: theme.strings.collapse
                )
                // The touch area reaches into the field's padding.
                .padding(.top, -fieldPadding(theme).top)
                .padding(.bottom, -8)
            }
            headerView(theme: theme)
            if let limit = viewModel.characterLimit {
                let count = viewModel.characterCount
                if Double(count) >= Double(limit) * 0.9 {
                    Text(String(format: theme.strings.characterCount, count, limit))
                        .font(theme.fonts.caption)
                        .foregroundStyle(count >= limit ? theme.colors.destructive : theme.colors.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            HStack(alignment: .bottom, spacing: 6) {
                let isIdle = !isHoldingToRecord && showsAccessories
                if isIdle, attachmentPlacement == .insideField(.leading) {
                    accessoryButton(theme: theme)
                }
                if isIdle { fieldAccessory(.leading) }
                ComposerView(viewModel: viewModel, placeholder: placeholder, keyCommands: keyCommands, pasteHandler: attachmentReceiver)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                        if showsAccessories { besideButtonsTextWidth = width }
                    }
                if isIdle { fieldAccessory(.trailing) }
                if isIdle, attachmentPlacement == .insideField(.trailing) {
                    accessoryButton(theme: theme)
                }
            }
            // The text stays in place (keeping focus and the keyboard) under the voice rows.
            .opacity(isHoldingToRecord ? 0 : 1)
            .allowsHitTesting(!isHoldingToRecord)
            .overlay(alignment: .bottom) {
                if isHoldingToRecord {
                    VoiceRecordingRow(viewModel: viewModel)
                }
            }
        }
        .padding(fieldPadding(theme))
        .composerMorphingSurface(theme.partSurface, in: RoundedRectangle(cornerRadius: theme.metrics.fieldCornerRadius, style: .continuous), id: .surface, namespace: morph)
        .overlay {
            if let border = theme.colors.fieldBorder, !theme.isUnified {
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
                case .edit(let edit):
                    ComposerEditBanner(theme: theme, kind: edit.kind) { viewModel.cancelMode() }
                case .newMessage:
                    EmptyView()
                }
            }
        }
    }

    /// Inside the shared surface the field needs little side padding: the buttons give it room.
    private func fieldPadding(_ theme: ComposerTheme) -> EdgeInsets {
        var padding = theme.metrics.fieldPadding
        if theme.isUnified {
            padding.leading = 4
            padding.trailing = 4
        }
        return padding
    }

    private func isShown(_ accessory: Accessory) -> Bool {
        accessory.visibility == .always || viewModel.isEmpty
    }

    /// Holding the microphone to record (past a tap): the field shows the hold row.
    private var isHoldingToRecord: Bool {
        viewModel.voiceState == .recording && !viewModel.isVoiceRecordingHandsFree && viewModel.isVoiceHoldShown
    }

    var isTrailingAccessoryShown: Bool {
        trailingAccessory.map(isShown) == true && !isHoldingToRecord && !viewModel.isVoiceRecordingHandsFree
    }

    func isFieldAccessoryShown(_ edge: ComposerAccessoryPlacement.Edge) -> Bool {
        fieldAccessories[edge].map(isShown) == true
    }

    @ViewBuilder
    private func fieldAccessory(_ edge: ComposerAccessoryPlacement.Edge) -> some View {
        if let accessory = fieldAccessories[edge], isShown(accessory) {
            accessory.content()
                .transition(.scale(scale: 0.5).combined(with: .opacity))
        }
    }

    enum TrailingKind: Hashable {
        case holdMicrophone, tapMicrophone, send
    }

    /// Which button the trailing slot shows; changes animate as a morph.
    var trailingKind: TrailingKind {
        let isEditing = if case .edit = viewModel.mode { true } else { false }
        let offersMicrophone = viewModel.hasVoiceRecorder && !viewModel.hasText && !isEditing && !viewModel.isPlainTextMode
        switch viewModel.voiceState {
        case .idle where offersMicrophone:
            return viewModel.voiceRecordingGesture == .hold ? .holdMicrophone : .tapMicrophone
        case .recording where viewModel.voiceRecordingGesture == .hold && !viewModel.isVoiceRecordingLocked:
            // One view for the whole hold, so the gesture survives recording starting.
            return .holdMicrophone
        default:
            return .send
        }
    }

    /// The send button, or the app's own.
    private func sendButton(for configuration: ComposerSendButton.Configuration, theme: ComposerTheme) -> AnyView {
        if let customSendButton {
            customSendButton(configuration)
        } else {
            AnyView(ComposerSendButton(configuration: configuration, theme: theme))
        }
    }

    @ViewBuilder
    private func trailingButton(theme: ComposerTheme) -> some View {
        let morph = AnyTransition.scale(scale: 0.3).combined(with: .opacity)
        switch trailingKind {
        case .holdMicrophone:
            VoiceHoldButton(viewModel: viewModel, customLabel: customRecordButton)
                .transition(morph)
        case .tapMicrophone:
            Button {
                Task { await viewModel.startVoiceRecording() }
            } label: {
                if let customRecordButton {
                    customRecordButton(VoiceRecordButtonState())
                } else {
                    CircleIcon(image: theme.icons.voice, theme: theme)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(theme.strings.recordVoice)
            .transition(morph)
        case .send:
            let isEditing = if case .edit = viewModel.mode { true } else { false }
            sendButton(
                for: ComposerSendButton.Configuration(
                    isEnabled: viewModel.canSend || (isEditing && viewModel.isSendingAllowed),
                    isEditing: isEditing,
                    send: { viewModel.send() }
                ),
                theme: theme
            )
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

/// Takes files dropped anywhere on the bar. Dragged text and links are left to the text view.
private struct AttachmentDropDelegate: DropDelegate {
    @Binding var isTargeted: Bool
    let receive: (([NSItemProvider]) -> Void)?

    private func attachments(in info: DropInfo) -> [NSItemProvider] {
        info.itemProviders(for: AttachmentLoader.dropTypes).filter(\.isComposerAttachment)
    }

    func validateDrop(info: DropInfo) -> Bool {
        receive != nil && !attachments(in: info).isEmpty
    }

    func dropEntered(info: DropInfo) {
        isTargeted = true
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        let attachments = attachments(in: info)
        guard let receive, !attachments.isEmpty else { return false }
        receive(attachments)
        return true
    }
}

/// When the handle to drag the field taller shows; see ``ComposerBar/expandHandle(_:)``.
public enum ComposerExpandHandleVisibility: Hashable, Sendable {
    case hidden
    /// Only with the formatting toolbar.
    case whileFormatting
    case always
}

/// When an accessory button shows.
public enum ComposerAccessoryVisibility: Hashable, Sendable {
    case always
    /// Only while nothing is typed, like WhatsApp's camera button.
    case whileEmpty
}

/// A bare icon button sized to the field's text, for ``ComposerBar/fieldAccessory(_:visibility:_:)``.
public struct ComposerFieldButton: View {
    @Environment(\.composerTheme) private var theme
    private let image: Image
    private let label: String
    private let tint: Color?
    private let action: () -> Void

    /// - Parameters:
    ///   - image: The icon.
    ///   - label: The accessibility label.
    ///   - tint: The icon's colour; the theme's secondary text colour when `nil`.
    ///   - action: What a tap does.
    public init(_ image: Image, label: String, tint: Color? = nil, action: @escaping () -> Void) {
        self.image = image
        self.label = label
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        let lineHeight = theme.text.font.lineHeight
        Button(action: action) {
            image
                .font(.system(size: lineHeight * 0.8, weight: .regular))
                .foregroundStyle(tint ?? theme.colors.secondaryText)
                .frame(width: lineHeight + 4, height: lineHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A round button like the bar's own, for ``ComposerBar/trailingAccessory(visibility:_:)``
/// and custom "+" buttons.
public struct ComposerCircleButton: View {
    @Environment(\.composerTheme) private var theme
    private let image: Image
    private let label: String
    private let tint: Color?
    private let action: () -> Void

    /// - Parameters:
    ///   - image: The icon.
    ///   - label: The accessibility label.
    ///   - tint: The icon's colour; the theme's accent (or the app's tint) when `nil`.
    ///   - action: What a tap does.
    public init(_ image: Image, label: String, tint: Color? = nil, action: @escaping () -> Void) {
        self.image = image
        self.label = label
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            CircleIcon(image: image, theme: theme, tint: tint)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

extension EnvironmentValues {
    /// The theme of the enclosing ``ComposerBar``, as drawn.
    public var composerTheme: ComposerTheme {
        get { self[ComposerThemeKey.self] }
        set { self[ComposerThemeKey.self] = newValue }
    }
}

private struct ComposerThemeKey: EnvironmentKey {
    static var defaultValue: ComposerTheme { .standard }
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
            .composerSurface(theme.partSurface, in: Circle(), interactive: true)
            .contentShape(Circle())
    }
}
#endif
