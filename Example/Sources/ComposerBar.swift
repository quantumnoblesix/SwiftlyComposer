import SwiftUI
import SwiftlyComposer

struct ComposerBar: View {
    let composer: ComposerViewModel
    let send: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                ComposerView(
                    viewModel: composer,
                    placeholder: "Message",
                    keyCommands: [.enter(title: "Send", action: send)]
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 18))

                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                }
                .disabled(composer.isEmpty)
                .accessibilityLabel("Send")
            }
            if !composer.isPlainTextMode {
                FormattingToolbar(composer: composer)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct FormattingToolbar: View {
    let composer: ComposerViewModel
    @State private var linkSheet: LinkAction?

    private static let actions: [(ComposerAction, String, String)] = [
        (.bold, "bold", "Bold"),
        (.italic, "italic", "Italic"),
        (.underline, "underline", "Underline"),
        (.strikethrough, "strikethrough", "Strikethrough"),
        (.inlineCode, "chevron.left.forwardslash.chevron.right", "Inline code"),
        (.link, "link", "Link"),
        (.unorderedList, "list.bullet", "Bulleted list"),
        (.orderedList, "list.number", "Numbered list"),
        (.indent, "increase.indent", "Indent"),
        (.unindent, "decrease.indent", "Unindent"),
        (.quote, "text.quote", "Quote"),
        (.codeBlock, "curlybraces", "Code block"),
        (.undo, "arrow.uturn.backward", "Undo"),
        (.redo, "arrow.uturn.forward", "Redo"),
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Self.actions, id: \.0) { action, symbol, label in
                    let state = composer.actionStates[action] ?? .disabled
                    Button {
                        if action == .link {
                            linkSheet = composer.linkAction
                        } else {
                            composer.apply(action)
                        }
                    } label: {
                        Image(systemName: symbol)
                            .frame(width: 34, height: 30)
                            .background(state == .reversed ? Color.accentColor.opacity(0.2) : .clear, in: .rect(cornerRadius: 6))
                    }
                    .disabled(state == .disabled)
                    .accessibilityLabel(label)
                    .accessibilityAddTraits(state == .reversed ? .isSelected : [])
                }
            }
        }
        .sheet(item: $linkSheet) { action in
            LinkEditor(composer: composer, action: action)
                .presentationDetents([.medium])
        }
    }
}

extension LinkAction: @retroactive Identifiable {
    public var id: String { String(describing: self) }
}

struct LinkEditor: View {
    let composer: ComposerViewModel
    let action: LinkAction
    @State private var url = ""
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("URL", text: $url)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if needsText {
                    TextField("Text", text: $text)
                }
                if case .edit = action {
                    Button("Remove link", role: .destructive) {
                        composer.removeLinks()
                        dismiss()
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit link" : "Add link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if needsText, !text.isEmpty {
                            composer.setLink(url, text: text)
                        } else {
                            composer.setLink(url)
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
    private var needsText: Bool {
        action == .createWithText || isEditing
    }
}
