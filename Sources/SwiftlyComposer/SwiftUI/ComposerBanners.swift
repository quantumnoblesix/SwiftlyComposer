#if canImport(UIKit)
import SwiftUI

/// The banner above the text while replying: who and what is being replied to.
public struct ComposerReplyBanner: View {
    private let reply: ComposerReply
    private let theme: ComposerTheme
    private let onClose: () -> Void

    public init(reply: ComposerReply, theme: ComposerTheme, onClose: @escaping () -> Void) {
        self.reply = reply
        self.theme = theme
        self.onClose = onClose
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Capsule()
                .fill(theme.accentStyle)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: reply.isThreaded ? theme.strings.replyingInThread : theme.strings.replyingTo, placeholder(for: reply.senderName, length: 8)))
                    .font(theme.fonts.bannerTitle)
                    .lineLimit(1)
                Text(placeholder(for: reply.preview, length: 24))
                    .font(theme.fonts.bannerBody)
                    .foregroundStyle(theme.colors.secondaryText)
                    .lineLimit(2)
            }
            .redacted(reason: reply.isLoading ? .placeholder : [])
            Spacer(minLength: 0)
            ComposerBannerCloseButton(theme: theme, action: onClose)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(8)
        .background(theme.colors.bannerBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Something for the redacted banner to draw while the message is loading.
    private func placeholder(for text: String, length: Int) -> String {
        reply.isLoading && text.isEmpty ? String(repeating: "–", count: length) : text
    }
}

/// The banner above the text while editing a message.
public struct ComposerEditBanner: View {
    private let theme: ComposerTheme
    private let kind: ComposerEdit.Kind
    private let onClose: () -> Void

    public init(theme: ComposerTheme, kind: ComposerEdit.Kind = .message, onClose: @escaping () -> Void) {
        self.theme = theme
        self.kind = kind
        self.onClose = onClose
    }

    private var title: String {
        switch kind {
        case .message: theme.strings.editing
        case .addCaption: theme.strings.addingCaption
        case .editCaption: theme.strings.editingCaption
        }
    }

    public var body: some View {
        HStack(spacing: 6) {
            theme.icons.edit
            Text(title)
            Spacer(minLength: 0)
            ComposerBannerCloseButton(theme: theme, action: onClose)
        }
        .font(theme.fonts.bannerTitle)
        .foregroundStyle(theme.colors.secondaryText)
    }
}

struct ComposerBannerCloseButton: View {
    let theme: ComposerTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            theme.icons.close
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(theme.colors.secondaryText)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.strings.cancel)
    }
}
#endif
