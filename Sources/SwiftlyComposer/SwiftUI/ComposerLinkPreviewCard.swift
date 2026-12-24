#if canImport(UIKit)
import SwiftUI

/// A compact card with a link's image, title and site, and a button to close it.
/// Empty while there is nothing to show.
public struct ComposerLinkPreviewCard: View {
    private let state: ComposerLinkPreviewModel.State
    private let theme: ComposerTheme
    private let strings: ComposerLinkPreviewStrings
    private let onClose: () -> Void

    /// The decoded image with its source, so that it never shows for another link.
    @State private var decoded: (source: ComposerLinkPreview.ImageSource, image: UIImage)?
    @ScaledMetric(relativeTo: .subheadline) private var scaledImageSize: CGFloat = 44

    /// A card that follows a model and dismisses its preview.
    public init(model: ComposerLinkPreviewModel, theme: ComposerTheme, strings: ComposerLinkPreviewStrings = ComposerLinkPreviewStrings()) {
        self.init(state: model.state, theme: theme, strings: strings) { model.dismiss() }
    }

    /// A card for a state of your own.
    public init(
        state: ComposerLinkPreviewModel.State,
        theme: ComposerTheme,
        strings: ComposerLinkPreviewStrings = ComposerLinkPreviewStrings(),
        onClose: @escaping () -> Void
    ) {
        self.state = state
        self.theme = theme
        self.strings = strings
        self.onClose = onClose
    }

    public var body: some View {
        switch state {
        case .hidden:
            EmptyView()
        case .loading(let url):
            card(title: strings.loading, site: ComposerLinkPreview.site(of: url)) {
                ProgressView()
            }
        case .loaded(let preview):
            card(title: preview.title ?? preview.summary ?? preview.displayedSite, site: preview.displayedSite) {
                if let decoded, decoded.source == preview.image {
                    Image(uiImage: decoded.image)
                        .resizable()
                        .scaledToFill()
                } else {
                    (theme.icons.actions[.link] ?? Image(systemName: "link"))
                        .foregroundStyle(theme.colors.secondaryText)
                }
            }
            .task(id: preview.image) {
                guard let source = preview.image else { return }
                decoded = await Self.decode(source).map { (source, $0) }
            }
        }
    }

    private func card(title: String, site: String, @ViewBuilder picture: () -> some View) -> some View {
        let imageSize = min(scaledImageSize, 72)
        return HStack(spacing: 0) {
            HStack(spacing: 10) {
                Color.clear
                    .frame(width: imageSize, height: imageSize)
                    .background(theme.colors.bannerBackground)
                    .overlay { picture() }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(theme.fonts.bannerTitle)
                        .lineLimit(2)
                    if site != title {
                        Text(site)
                            .font(theme.fonts.caption)
                            .foregroundStyle(theme.colors.secondaryText)
                            .lineLimit(1)
                            // The end of a host says whose site it is.
                            .truncationMode(.head)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([strings.linkPreview, title, site].joined(separator: ", "))
            Button(action: onClose) {
                theme.icons.close
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(theme.colors.secondaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(strings.remove)
        }
        .background(theme.colors.bannerBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @concurrent
    private static func decode(_ image: ComposerLinkPreview.ImageSource) async -> UIImage? {
        ComposerLinkPreview.thumbnail(of: image, maximumSize: 220)
    }
}
#endif
