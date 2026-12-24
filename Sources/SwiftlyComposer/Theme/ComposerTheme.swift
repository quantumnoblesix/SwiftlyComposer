#if canImport(UIKit)
import SwiftUI
import UIKit

/// The complete look of a composer: the text inside the field (``ComposerStyle``)
/// and the chrome around it, such as the field surface, buttons, banners and
/// toolbar.
///
/// Out of the box the composer follows the app: its buttons use the tint set
/// with SwiftUI's `tint(_:)` (the app's accent colour unless changed), and on
/// iOS 26 and later its text uses the font set with `font(_:)`. Set a value
/// in the theme to override it:
///
/// ```swift
/// var theme = ComposerTheme.standard
/// theme.text.font = ComposerStyle.font(named: "Satoshi-Regular", size: 16)
/// theme.colors.accent = Color("BrandTeal")
/// theme.surface = .solid(Color(.secondarySystemBackground))
/// ComposerTheme.default = theme   // every composer created from now on
/// ```
public struct ComposerTheme {
    /// Fonts and colours of the text inside the field.
    public var text: ComposerStyle
    public var colors: Colors
    public var fonts: Fonts
    public var metrics: Metrics
    public var icons: Icons
    public var strings: ComposerStrings
    /// How the field, buttons and toolbar are filled.
    public var surface: ComposerSurface
    /// How voice-message waveforms are drawn.
    public var waveform: VoiceWaveformStyle
    /// Whether the buttons and the field each have their own surface, or share one.
    public var barStyle: ComposerBarStyle

    public init(
        text: ComposerStyle = ComposerStyle(),
        colors: Colors = Colors(),
        fonts: Fonts = Fonts(),
        metrics: Metrics = Metrics(),
        icons: Icons = Icons(),
        strings: ComposerStrings = ComposerStrings(),
        surface: ComposerSurface = .glass,
        waveform: VoiceWaveformStyle = .bars,
        barStyle: ComposerBarStyle = .separated
    ) {
        self.text = text
        self.colors = colors
        self.fonts = fonts
        self.metrics = metrics
        self.icons = icons
        self.strings = strings
        self.surface = surface
        self.waveform = waveform
        self.barStyle = barStyle
    }

    /// System fonts and colours, with Liquid Glass on iOS 26 and later.
    public static var standard: ComposerTheme { ComposerTheme() }

    /// The theme of every ``ComposerViewModel`` created without one. Set it
    /// once when the app starts to style all its composers.
    @MainActor public static var `default` = ComposerTheme()

    /// A theme whose field text and chrome use the same font family.
    /// `font` is the field's font; banners and captions are derived from it.
    /// `accent` `nil` follows the app's tint.
    public static func with(font: UIFont, accent: Color? = nil) -> ComposerTheme {
        var theme = ComposerTheme()
        theme.text.font = font
        theme.fonts = Fonts(derivedFrom: font)
        theme.colors.accent = accent
        return theme
    }

    // MARK: - Parts

    public struct Colors {
        /// Send button, "+" button, active toolbar items and recording controls;
        /// `nil` follows the app's tint (SwiftUI's `tint(_:)`).
        public var accent: Color?
        /// Icons and text on top of ``accent``.
        public var onAccent: Color
        /// Secondary text: banners, timers, counters.
        public var secondaryText: Color
        /// Disabled buttons.
        public var disabled: Color
        /// Delete and recording indicators; the character counter at the limit.
        public var destructive: Color
        /// Background of the bar behind the field, or `nil` for none.
        public var barBackground: Color?
        /// Fill of reply and edit banners inside the field.
        public var bannerBackground: Color
        /// Border drawn around the field, or `nil` for none.
        public var fieldBorder: Color?
        /// Waveform bars of voice messages.
        public var waveform: Color

        public init(
            accent: Color? = nil,
            onAccent: Color = .white,
            secondaryText: Color = .secondary,
            disabled: Color = Color(.tertiaryLabel),
            destructive: Color = .red,
            barBackground: Color? = nil,
            bannerBackground: Color = Color(.tertiarySystemFill),
            fieldBorder: Color? = nil,
            waveform: Color = .primary
        ) {
            self.accent = accent
            self.onAccent = onAccent
            self.secondaryText = secondaryText
            self.disabled = disabled
            self.destructive = destructive
            self.barBackground = barBackground
            self.bannerBackground = bannerBackground
            self.fieldBorder = fieldBorder
            self.waveform = waveform
        }
    }

    /// Fonts of the chrome. The field's own font is ``ComposerStyle/font``.
    /// Left as they are, they follow the app's SwiftUI font on iOS 26 and later.
    public struct Fonts: Equatable {
        public var bannerTitle: Font
        public var bannerBody: Font
        public var caption: Font
        /// The voice recording's timer.
        public var timer: Font
        public var suggestionTitle: Font
        public var suggestionSubtitle: Font

        public init(
            bannerTitle: Font = .subheadline.weight(.semibold),
            bannerBody: Font = .subheadline,
            caption: Font = .caption.monospacedDigit(),
            timer: Font = .body.monospacedDigit(),
            suggestionTitle: Font = .body.weight(.semibold),
            suggestionSubtitle: Font = .caption
        ) {
            self.bannerTitle = bannerTitle
            self.bannerBody = bannerBody
            self.caption = caption
            self.timer = timer
            self.suggestionTitle = suggestionTitle
            self.suggestionSubtitle = suggestionSubtitle
        }

        /// Chrome fonts in the family of `font`, scaling with Dynamic Type.
        public init(derivedFrom font: UIFont) {
            func scaled(_ size: CGFloat, _ weight: UIFont.Weight, _ style: UIFont.TextStyle) -> Font {
                let descriptor = font.fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
                let base = UIFont(descriptor: descriptor, size: size)
                return Font(UIFontMetrics(forTextStyle: style).scaledFont(for: base))
            }
            let size = font.pointSize
            self.init(
                bannerTitle: scaled(size * 0.88, .semibold, .subheadline),
                bannerBody: scaled(size * 0.88, .regular, .subheadline),
                caption: scaled(size * 0.75, .medium, .caption1).monospacedDigit(),
                timer: scaled(size, .regular, .body).monospacedDigit(),
                suggestionTitle: scaled(size, .semibold, .body),
                suggestionSubtitle: scaled(size * 0.75, .regular, .caption1)
            )
        }
    }

    public struct Metrics {
        /// Corner radius of the field; a single line is never rounder than a capsule.
        public var fieldCornerRadius: CGFloat
        /// Space between the field's edge and its text.
        public var fieldPadding: EdgeInsets
        /// Size of the round buttons next to the field.
        public var buttonSize: CGFloat
        /// Space between the field and the buttons.
        public var spacing: CGFloat
        /// Space around the whole bar.
        public var barPadding: EdgeInsets
        /// Corner radius of the shared surface in ``ComposerBarStyle/unified``;
        /// a single line is never rounder than a capsule.
        public var containerCornerRadius: CGFloat
        /// Space between the shared surface's edge and its buttons in ``ComposerBarStyle/unified``.
        public var containerPadding: EdgeInsets

        public init(
            fieldCornerRadius: CGFloat = 20,
            fieldPadding: EdgeInsets = EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14),
            buttonSize: CGFloat = 38,
            spacing: CGFloat = 8,
            barPadding: EdgeInsets = EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12),
            containerCornerRadius: CGFloat = 26,
            containerPadding: EdgeInsets = EdgeInsets(top: 5, leading: 5, bottom: 5, trailing: 5)
        ) {
            self.fieldCornerRadius = fieldCornerRadius
            self.fieldPadding = fieldPadding
            self.buttonSize = buttonSize
            self.spacing = spacing
            self.barPadding = barPadding
            self.containerCornerRadius = containerCornerRadius
            self.containerPadding = containerPadding
        }
    }

    public struct Icons {
        public var send: Image
        /// The send button while editing a message.
        public var confirmEdit: Image
        public var attach: Image
        public var photoLibrary: Image
        public var camera: Image
        public var files: Image
        public var formatting: Image
        public var voice: Image
        public var stopRecording: Image
        public var pauseRecording: Image
        /// Continues a paused recording.
        public var resumeRecording: Image
        /// Shown above the microphone while holding to record.
        public var lockRecording: Image
        public var deleteRecording: Image
        public var play: Image
        public var pause: Image
        public var close: Image
        public var edit: Image
        public var reply: Image
        /// Icons of formatting toolbar actions.
        public var actions: [ComposerAction: Image]

        public init(
            send: Image = Image(systemName: "arrow.up"),
            confirmEdit: Image = Image(systemName: "checkmark"),
            attach: Image = Image(systemName: "plus"),
            photoLibrary: Image = Image(systemName: "photo.on.rectangle"),
            camera: Image = Image(systemName: "camera"),
            files: Image = Image(systemName: "folder"),
            formatting: Image = Image(systemName: "textformat"),
            voice: Image = Image(systemName: "mic.fill"),
            stopRecording: Image = Image(systemName: "stop.fill"),
            pauseRecording: Image = Image(systemName: "pause.fill"),
            resumeRecording: Image = Image(systemName: "mic.fill"),
            lockRecording: Image = Image(systemName: "lock.open"),
            deleteRecording: Image = Image(systemName: "trash"),
            play: Image = Image(systemName: "play.fill"),
            pause: Image = Image(systemName: "pause.fill"),
            close: Image = Image(systemName: "xmark"),
            edit: Image = Image(systemName: "pencil"),
            reply: Image = Image(systemName: "arrowshape.turn.up.left.fill"),
            actions: [ComposerAction: Image] = Icons.defaultActionIcons
        ) {
            self.send = send
            self.confirmEdit = confirmEdit
            self.attach = attach
            self.photoLibrary = photoLibrary
            self.camera = camera
            self.files = files
            self.formatting = formatting
            self.voice = voice
            self.stopRecording = stopRecording
            self.pauseRecording = pauseRecording
            self.resumeRecording = resumeRecording
            self.lockRecording = lockRecording
            self.deleteRecording = deleteRecording
            self.play = play
            self.pause = pause
            self.close = close
            self.edit = edit
            self.reply = reply
            self.actions = actions
        }

        public static let defaultActionIcons: [ComposerAction: Image] = [
            .bold: Image(systemName: "bold"),
            .italic: Image(systemName: "italic"),
            .underline: Image(systemName: "underline"),
            .strikethrough: Image(systemName: "strikethrough"),
            .inlineCode: Image(systemName: "chevron.left.forwardslash.chevron.right"),
            .link: Image(systemName: "link"),
            .unorderedList: Image(systemName: "list.bullet"),
            .orderedList: Image(systemName: "list.number"),
            .indent: Image(systemName: "increase.indent"),
            .unindent: Image(systemName: "decrease.indent"),
            .quote: Image(systemName: "text.quote"),
            .codeBlock: Image(systemName: "curlybraces"),
            .spoiler: Image(systemName: "eye.slash"),
            .heading1: Image(systemName: "1.square"),
            .heading2: Image(systemName: "2.square"),
            .heading3: Image(systemName: "3.square"),
            .heading4: Image(systemName: "4.square"),
            .heading5: Image(systemName: "5.square"),
            .heading6: Image(systemName: "6.square"),
            .undo: Image(systemName: "arrow.uturn.backward"),
            .redo: Image(systemName: "arrow.uturn.forward"),
        ]
    }
}

/// Parts of the bar that turn into one another when recording starts or ends.
enum ComposerMorphID: Hashable {
    /// The field (or the shared surface) and the recording capsule.
    case surface
    /// The "+" button and the delete button.
    case leading
    /// The microphone and the send button.
    case trailing
}

/// How the parts of ``ComposerBar`` sit on their surfaces.
public enum ComposerBarStyle: Hashable, Sendable {
    /// Each part on its own surface: round buttons beside the field (the default).
    case separated
    /// One surface around the whole bar, like WhatsApp: the buttons and the
    /// field sit flat inside it. Text that wraps takes the full width above the
    /// buttons, which line the bottom edge.
    case unified
}

/// How the composer's field, buttons and toolbar are filled.
public enum ComposerSurface {
    /// Liquid Glass on iOS 26 and later; a regular material before.
    case glass
    /// A material on every iOS version.
    case material(Material)
    /// A flat colour.
    case solid(Color)
}

/// Every user-visible string of the composer, in English by default.
public struct ComposerStrings {
    public var send = "Send"
    public var confirmEdit = "Save"
    public var attach = "Add attachment"
    public var photoLibrary = "Photos"
    public var camera = "Camera"
    public var files = "Files"
    public var formatting = "Text formatting"
    public var recordVoice = "Record voice message"
    public var stopRecording = "Stop recording"
    public var pauseRecording = "Pause recording"
    public var resumeRecording = "Continue recording"
    public var deleteRecording = "Delete recording"
    public var play = "Play"
    public var pause = "Pause"
    public var cancel = "Cancel"
    public var slideToCancel = "Slide to cancel"
    /// The microphone's accessibility hint in hold mode.
    public var holdToRecord = "Hold to record and release to send, or tap to record hands-free"
    public var editing = "Editing"
    /// The banner's title while adding a caption to an attachment.
    public var addingCaption = "Adding a caption"
    /// The banner's title while editing an attachment's caption.
    public var editingCaption = "Editing caption"
    /// The expand handle's accessibility labels.
    public var expand = "Expand"
    public var collapse = "Collapse"
    /// `%@` is the name of the message's sender.
    public var replyingTo = "Replying to %@"
    /// `%@` is the name of the message's sender.
    public var replyingInThread = "Replying in thread to %@"
    public var addLink = "Add link"
    public var editLink = "Edit link"
    public var removeLink = "Remove link"
    public var linkURL = "URL"
    public var linkText = "Text"
    public var save = "Save"
    public var microphoneDenied = "Allow microphone access in Settings to record voice messages."
    public var openSettings = "Open Settings"
    public var recordingFailed = "The voice message couldn't be recorded. Try again."
    public var sendingVoiceFailed = "The voice message couldn't be sent. Try again."
    /// `%1$d` is the number of characters, `%2$d` the limit.
    public var characterCount = "%1$d/%2$d"
    public var formatMenu = "Format"
    public var bold = "Bold"
    public var italic = "Italic"
    public var underline = "Underline"
    public var strikethrough = "Strikethrough"
    public var inlineCode = "Code"
    public var link = "Link"
    public var bulletedList = "Bulleted list"
    public var numberedList = "Numbered list"
    public var indent = "Indent"
    public var unindent = "Unindent"
    public var quote = "Quote"
    public var codeBlock = "Code block"
    public var spoiler = "Spoiler"
    /// `%d` is the heading's level, from 1 to 6.
    public var heading = "Heading %d"
    public var undo = "Undo"
    public var redo = "Redo"
    /// Closes an alert that only informs.
    public var ok = "OK"

    /// The strings of the attachment tray.
    public var attachments = ComposerAttachmentStrings()
    /// The strings of the link preview card.
    public var linkPreview = ComposerLinkPreviewStrings()
    /// The strings of the send button's menu and the scheduling sheet.
    public var sendOptions = ComposerSendOptionStrings()
    /// The strings for transcribing a voice message.
    public var transcription = VoiceTranscriptionStrings()

    public init() {}

    /// The accessibility label of a toolbar action.
    public func label(for action: ComposerAction) -> String {
        switch action {
        case .bold: bold
        case .italic: italic
        case .underline: underline
        case .strikethrough: strikethrough
        case .inlineCode: inlineCode
        case .spoiler: spoiler
        case .heading1, .heading2, .heading3, .heading4, .heading5, .heading6: String(format: heading, action.headingLevel ?? 1)
        case .link: link
        case .unorderedList: bulletedList
        case .orderedList: numberedList
        case .indent: indent
        case .unindent: unindent
        case .quote: quote
        case .codeBlock: codeBlock
        case .undo: undo
        case .redo: redo
        }
    }

    var formatMenuTitles: FormatMenuTitles {
        FormatMenuTitles(menu: formatMenu, bold: bold, italic: italic, underline: underline, strikethrough: strikethrough, inlineCode: inlineCode, spoiler: spoiler)
    }
}

// MARK: - Following the app

extension ComposerTheme {
    /// The theme with the app's font in place of fonts that weren't chosen.
    func resolved(environmentFont: UIFont?) -> ComposerTheme {
        guard let environmentFont else { return self }
        var theme = self
        theme.text = text.resolved(environmentFont: environmentFont)
        if fonts == Fonts() { theme.fonts = Fonts(derivedFrom: environmentFont) }
        return theme
    }

    /// The accent as a fill: the theme's colour, or the app's tint.
    var accentStyle: AnyShapeStyle {
        colors.accent.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tint)
    }

    var isUnified: Bool { barStyle == .unified }

    /// The surface of a part inside the bar: its own, or none when the bar shares one.
    var partSurface: ComposerSurface? { isUnified ? nil : surface }

    func accentStyle(opacity: Double) -> AnyShapeStyle {
        colors.accent.map { AnyShapeStyle($0.opacity(opacity)) } ?? AnyShapeStyle(.tint.opacity(opacity))
    }
}

extension EnvironmentValues {
    /// The font the app set with `font(_:)`, as a `UIFont` (iOS 26 and later).
    var composerAppFont: UIFont? {
        guard let font, #available(iOS 26.0, *) else { return nil }
        return font.resolve(in: fontResolutionContext).ctFont as UIFont
    }
}

// MARK: - Surfaces

extension View {
    /// Fills the view with a composer surface in `shape`.
    ///
    /// Glass is drawn as a separate shape behind the content: on iOS 26 and
    /// later, content inside `glassEffect` is re-hosted by SwiftUI, which
    /// breaks a focused text view (it resigns and the view graph cycles).
    @ViewBuilder
    func composerSurface<S: Shape>(_ surface: ComposerSurface, in shape: S, interactive: Bool = false) -> some View {
        switch surface {
        case .glass:
            if #available(iOS 26.0, *) {
                self.background {
                    Color.clear.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
                }
            } else {
                self.background(.regularMaterial, in: shape)
            }
        case .material(let material):
            self.background(material, in: shape)
        case .solid(let color):
            self.background(color, in: shape)
        }
    }

    /// Fills the view with a composer surface in `shape`, or leaves it bare when `nil`.
    @ViewBuilder
    func composerSurface<S: Shape>(_ surface: ComposerSurface?, in shape: S, interactive: Bool = false) -> some View {
        if let surface {
            composerSurface(surface, in: shape, interactive: interactive)
        } else {
            self
        }
    }

    /// The shared surface of ``ComposerBarStyle/unified`` around `self`; nothing in the separated style.
    @ViewBuilder
    func composerContainer(_ theme: ComposerTheme, morph: Namespace.ID? = nil) -> some View {
        if theme.isUnified {
            let shape = RoundedRectangle(cornerRadius: theme.metrics.containerCornerRadius, style: .continuous)
            self
                .padding(theme.metrics.containerPadding)
                .composerMorphingSurface(theme.surface, in: shape, id: .surface, namespace: morph)
                .overlay {
                    if let border = theme.colors.fieldBorder {
                        shape.strokeBorder(border, lineWidth: 0.5)
                    }
                }
        } else {
            self
        }
    }

    /// A surface behind the view that morphs into the surface with the same `id`
    /// when one replaces the other, e.g. the field into the recording capsule.
    @ViewBuilder
    func composerMorphingSurface<S: Shape>(_ surface: ComposerSurface?, in shape: S, id: ComposerMorphID, namespace: Namespace.ID?) -> some View {
        if let surface {
            self.background {
                Color.clear
                    .composerSurface(surface, in: shape)
                    .composerMorph(id, in: namespace)
            }
        } else {
            self
        }
    }

    /// Morphs into the view with the same `id` when one replaces the other.
    @ViewBuilder
    func composerMorph(_ id: ComposerMorphID, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }

    /// Fills the view with a colour, or the app's tint when `nil`: tinted
    /// glass on iOS 26, a flat fill before.
    @ViewBuilder
    func composerProminentSurface<S: Shape>(_ surface: ComposerSurface, tint: Color?, in shape: S) -> some View {
        if case .glass = surface, #available(iOS 26.0, *) {
            self.background {
                if let tint {
                    Color.clear.glassEffect(.regular.tint(tint).interactive(), in: shape)
                } else {
                    // The tint can't be read as a colour: glass over a tinted fill.
                    ZStack {
                        shape.fill(.tint)
                        Color.clear.glassEffect(.clear.interactive(), in: shape)
                    }
                }
            }
        } else if let tint {
            self.background(tint, in: shape)
        } else {
            self.background(.tint, in: shape)
        }
    }
}
#endif
