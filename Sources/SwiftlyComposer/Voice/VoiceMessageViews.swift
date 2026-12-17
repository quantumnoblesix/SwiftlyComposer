#if canImport(UIKit)
import SwiftUI

/// Bars for a list of levels between 0 and 1, with optional playback progress
/// and dragging to seek.
public struct VoiceWaveformView: View {
    private let levels: [Float]
    private let progress: Double?
    private let color: Color
    private let onSeek: ((Double) -> Void)?

    public init(levels: [Float], progress: Double? = nil, color: Color, onSeek: ((Double) -> Void)? = nil) {
        self.levels = levels
        self.progress = progress
        self.color = color
        self.onSeek = onSeek
    }

    public var body: some View {
        GeometryReader { proxy in
            let barWidth: CGFloat = 2.5
            let gap: CGFloat = 2
            let count = max(1, Int((proxy.size.width + gap) / (barWidth + gap)))
            let shown = Self.resample(levels, to: count)
            Canvas { context, size in
                for (index, level) in shown.enumerated() {
                    let height = max(3, CGFloat(level) * size.height)
                    let rect = CGRect(
                        x: CGFloat(index) * (barWidth + gap),
                        y: (size.height - height) / 2,
                        width: barWidth,
                        height: height
                    )
                    let played = progress.map { Double(index) / Double(count) < $0 } ?? true
                    context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(color.opacity(played ? 1 : 0.35)))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    onSeek?(min(1, max(0, value.location.x / proxy.size.width)))
                },
                including: onSeek == nil ? .none : .all
            )
        }
        .accessibilityHidden(true)
    }

    /// Picks `count` levels, keeping the most recent ones when there are more.
    static func resample(_ levels: [Float], to count: Int) -> [Float] {
        if levels.count <= count { return Array(repeating: 0, count: count - levels.count) + levels }
        return Waveform.downsample(levels, to: count)
    }
}

/// The row shown in place of the text while recording.
struct VoiceRecordingRow: View {
    let viewModel: ComposerViewModel
    @State private var pulse = false

    var body: some View {
        let theme = viewModel.theme
        HStack(spacing: 10) {
            Circle()
                .fill(theme.colors.destructive)
                .frame(width: 9, height: 9)
                .opacity(pulse ? 0.25 : 1)
                .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
                .onAppear { pulse = true }
            Text(Duration.seconds(viewModel.voiceElapsed).formatted(.time(pattern: .minuteSecond)))
                .font(theme.fonts.caption)
                .foregroundStyle(theme.colors.secondaryText)
            VoiceWaveformView(levels: viewModel.voiceLevels, color: theme.colors.waveform)
        }
        .frame(height: viewModel.style.font.lineHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(theme.strings.recordVoice)
        .accessibilityValue(Duration.seconds(viewModel.voiceElapsed).formatted(.time(pattern: .minuteSecond)))
    }
}

/// The row shown in place of the text while previewing a recording.
struct VoicePreviewRow: View {
    let viewModel: ComposerViewModel
    let message: VoiceMessage

    var body: some View {
        let theme = viewModel.theme
        let player = viewModel.voicePlayer
        HStack(spacing: 10) {
            Button {
                player.togglePlayback()
            } label: {
                (player.isPlaying ? theme.icons.pause : theme.icons.play)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.colors.accent)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? theme.strings.pause : theme.strings.play)
            VoiceWaveformView(
                levels: message.waveform,
                progress: player.progress,
                color: theme.colors.waveform,
                onSeek: { player.seek(to: $0) }
            )
            Text(Duration.seconds(message.duration * (player.progress > 0 ? player.progress : 1)).formatted(.time(pattern: .minuteSecond)))
                .font(theme.fonts.caption)
                .foregroundStyle(theme.colors.secondaryText)
        }
        .frame(height: max(24, viewModel.style.font.lineHeight))
    }
}
#endif
