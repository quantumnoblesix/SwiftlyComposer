#if canImport(UIKit)
import SwiftUI

/// A rich-text message composer.
///
/// ```swift
/// @State private var composer = ComposerViewModel()
///
/// ComposerView(viewModel: composer, placeholder: "Message",
///              keyCommands: [.enter { send(composer.content) }])
/// ```
///
/// The view sizes itself to its content between the view model's
/// `minHeight` and `maxCompressedHeight`, or takes `maxExpandedHeight` when
/// maximised. Focus is controlled with ``ComposerViewModel/focus()``.
public struct ComposerView: View {
    private let viewModel: ComposerViewModel
    private let placeholder: String
    private let keyCommands: [ComposerKeyCommand]
    private let pasteHandler: (([NSItemProvider]) -> Void)?
    @Environment(\.composerAppFont) private var appFont

    /// - Parameters:
    ///   - viewModel: The composer's state and commands.
    ///   - placeholder: Shown while the composer is empty; also its accessibility label.
    ///   - keyCommands: Hardware-keyboard shortcuts, e.g. `.enter { send() }`.
    ///   - pasteHandler: Receives pasted and dropped images, videos and files.
    ///     Without it, only text can be pasted or dropped.
    public init(
        viewModel: ComposerViewModel,
        placeholder: String = "",
        keyCommands: [ComposerKeyCommand] = [],
        pasteHandler: (([NSItemProvider]) -> Void)? = nil
    ) {
        self.viewModel = viewModel
        self.placeholder = placeholder
        self.keyCommands = keyCommands
        self.pasteHandler = pasteHandler
    }

    public var body: some View {
        ComposerTextViewRepresentable(
            viewModel: viewModel,
            placeholder: placeholder,
            keyCommands: keyCommands,
            pasteHandler: pasteHandler,
            contentHeight: viewModel.contentHeight,
            layoutRevision: viewModel.layoutRevision,
            isMaximised: viewModel.isMaximised,
            expansionDrag: viewModel.expansionDrag
        )
        .overlay(alignment: .topLeading) {
            if viewModel.isEmpty {
                Text(placeholder)
                    .font(Font(viewModel.style.font))
                    .foregroundStyle(Color(viewModel.style.placeholderColor))
                    .lineLimit(1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: appFont, initial: true) {
            viewModel.environmentFont = appFont
        }
    }
}

private struct ComposerTextViewRepresentable: UIViewRepresentable {
    let viewModel: ComposerViewModel
    let placeholder: String
    let keyCommands: [ComposerKeyCommand]
    let pasteHandler: (([NSItemProvider]) -> Void)?
    // Passed so that SwiftUI measures the view again when they change.
    let contentHeight: CGFloat
    let layoutRevision: Int
    let isMaximised: Bool
    let expansionDrag: CGFloat

    func makeUIView(context: Context) -> ComposerTextView {
        viewModel.textView
    }

    func updateUIView(_ textView: ComposerTextView, context: Context) {
        textView.composerKeyCommands = keyCommands
        textView.pasteHandler = pasteHandler
        textView.accessibilityLabel = placeholder
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ComposerTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.bounds.width
        guard width > 0, width.isFinite else { return nil }
        return CGSize(width: width, height: viewModel.height(forWidth: width))
    }
}
#endif
