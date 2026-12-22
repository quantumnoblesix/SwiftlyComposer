#if canImport(UIKit)
import SwiftUI

/// A horizontal toolbar of formatting actions, showing which are active.
public struct ComposerFormattingToolbar: View {
    public static let defaultActions: [ComposerAction] = [
        .bold, .italic, .underline, .strikethrough, .inlineCode, .link,
        .unorderedList, .orderedList, .indent, .unindent, .quote, .codeBlock,
    ]

    private let viewModel: ComposerViewModel
    private let actions: [ComposerAction]
    private let onClose: (() -> Void)?
    @State private var linkSheet: LinkSheet?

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
        HStack(spacing: 2) {
            if let onClose {
                Button(action: onClose) {
                    theme.icons.close
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.colors.secondaryText)
                .accessibilityLabel(theme.strings.cancel)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(actions, id: \.self) { action in
                        item(action, theme: theme)
                    }
                }
            }
        }
        .padding(4)
        .composerSurface(theme.surface, in: Capsule())
        .sheet(item: $linkSheet) { sheet in
            ComposerLinkEditor(viewModel: viewModel, action: sheet.action)
                .presentationDetents([.medium])
        }
    }

    private func item(_ action: ComposerAction, theme: ComposerTheme) -> some View {
        let state = viewModel.actionStates[action] ?? .disabled
        return Button {
            if action == .link {
                linkSheet = LinkSheet(action: viewModel.linkAction)
            } else {
                viewModel.apply(action)
            }
        } label: {
            (theme.icons.actions[action] ?? Image(systemName: "questionmark"))
                .font(.system(size: 16, weight: .medium))
                .frame(width: 36, height: 34)
                .foregroundStyle(state == .reversed ? theme.accentStyle : state == .disabled ? AnyShapeStyle(theme.colors.disabled) : AnyShapeStyle(Color.primary))
                .background(
                    state == .reversed ? theme.accentStyle(opacity: 0.18) : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state == .disabled)
        .accessibilityLabel(theme.strings.label(for: action))
        .accessibilityAddTraits(state == .reversed ? .isSelected : [])
    }
}

private struct LinkSheet: Identifiable {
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
