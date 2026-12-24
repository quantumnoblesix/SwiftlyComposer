#if canImport(UIKit)
import SwiftUI

/// A horizontal toolbar of formatting actions, showing which are active.
public struct ComposerFormattingToolbar: View {
    public static let defaultActions: [ComposerAction] = [
        .bold, .italic, .underline, .strikethrough, .inlineCode, .link,
        .unorderedList, .orderedList, .indent, .unindent, .quote, .codeBlock,
        .heading1, .heading2, .heading3, .spoiler,
    ]

    private let viewModel: ComposerViewModel
    private let actions: [ComposerAction]
    private let onClose: (() -> Void)?
    @State private var linkSheet: LinkSheet?
    /// How much larger or smaller than usual the user's text is.
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

    /// The sizes of the toolbar's buttons, which follow Dynamic Type up to a maximum so
    /// that a few buttons still fit on screen; the large content viewer shows them bigger.
    struct Sizes: Equatable {
        /// The font size of the icons.
        let icon: CGFloat
        /// The font size of the close icon.
        let closeIcon: CGFloat
        /// The background of an active button.
        let highlight: CGSize
        /// The width and height that respond to touch.
        let touchArea: CGFloat

        init(textScale: CGFloat) {
            icon = min(max(16 * textScale, 14), 26)
            closeIcon = icon * 13 / 16
            highlight = CGSize(width: icon + 20, height: icon + 18)
            touchArea = max(44, highlight.width + 4)
        }
    }

    /// - Parameters:
    ///   - viewModel: The composer to format.
    ///   - actions: The actions to show, in order.
    ///   - onClose: Shows a close button that calls it.
    public init(viewModel: ComposerViewModel, actions: [ComposerAction] = Self.defaultActions, onClose: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.actions = actions
        self.onClose = onClose
    }

    public var body: some View {
        let theme = viewModel.resolvedTheme
        let sizes = Sizes(textScale: textScale)
        // The touch areas meet; the space seen between the buttons is part of them.
        HStack(spacing: 0) {
            if let onClose {
                Button(action: onClose) {
                    theme.icons.close
                        .font(.system(size: sizes.closeIcon, weight: .bold))
                        .frame(width: sizes.touchArea, height: sizes.touchArea)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.colors.secondaryText)
                .accessibilityLabel(theme.strings.cancel)
                .accessibilityShowsLargeContentViewer { largeContent(theme.icons.close, title: theme.strings.cancel) }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(actions, id: \.self) { action in
                        item(action, theme: theme, sizes: sizes)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .composerSurface(theme.surface, in: Capsule())
        .sheet(item: $linkSheet) { sheet in
            ComposerLinkEditor(viewModel: viewModel, action: sheet.action)
                .presentationDetents([.medium])
        }
    }

    private func largeContent(_ icon: Image, title: String) -> some View {
        Label { Text(title) } icon: { icon }
    }

    private func item(_ action: ComposerAction, theme: ComposerTheme, sizes: Sizes) -> some View {
        let state = viewModel.actionStates[action] ?? .disabled
        let icon = theme.icons.actions[action] ?? Image(systemName: "questionmark")
        return Button {
            if action == .link {
                linkSheet = LinkSheet(action: viewModel.linkAction)
            } else {
                viewModel.apply(action)
            }
        } label: {
            icon
                .font(.system(size: sizes.icon, weight: .medium))
                .frame(width: sizes.highlight.width, height: sizes.highlight.height)
                .foregroundStyle(state == .reversed ? theme.accentStyle : state == .disabled ? AnyShapeStyle(theme.colors.disabled) : AnyShapeStyle(Color.primary))
                .background(
                    state == .reversed ? theme.accentStyle(opacity: 0.18) : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .frame(width: sizes.touchArea, height: sizes.touchArea)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state == .disabled)
        .accessibilityLabel(theme.strings.label(for: action))
        .accessibilityAddTraits(state == .reversed ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { largeContent(icon, title: theme.strings.label(for: action)) }
    }
}

struct LinkSheet: Identifiable {
    let id = UUID()
    let action: LinkAction
}

/// A form to add, edit or remove a link at the composer's selection.
public struct ComposerLinkEditor: View {
    private let viewModel: ComposerViewModel
    private let action: LinkAction
    @State private var url = ""
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    public init(viewModel: ComposerViewModel, action: LinkAction) {
        self.viewModel = viewModel
        self.action = action
    }

    public var body: some View {
        let strings = viewModel.resolvedTheme.strings
        NavigationStack {
            Form {
                TextField(strings.linkURL, text: $url)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if asksForText {
                    TextField(strings.linkText, text: $text)
                }
                if isEditing {
                    Button(strings.removeLink, role: .destructive) {
                        viewModel.removeLinks()
                        dismiss()
                    }
                }
            }
            .navigationTitle(isEditing ? strings.editLink : strings.addLink)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(strings.cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(strings.save) {
                        if asksForText, !text.isEmpty {
                            viewModel.setLink(url, text: text)
                        } else {
                            viewModel.setLink(url)
                        }
                        dismiss()
                    }
                    .disabled(url.isEmpty || (action == .createWithText && text.isEmpty))
                }
            }
            .onAppear {
                if case .edit(let current) = action { url = current }
            }
        }
    }

    private var isEditing: Bool {
        if case .edit = action { true } else { false }
    }

    /// Text is needed for a new link without selected text, and optional when editing.
    private var asksForText: Bool {
        action == .createWithText || isEditing
    }
}
#endif
