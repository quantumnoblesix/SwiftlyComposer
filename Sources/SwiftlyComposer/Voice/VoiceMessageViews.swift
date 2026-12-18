#if canImport(UIKit)
import SwiftUI

/// The row shown in place of the text while recording.
struct VoiceRecordingRow: View {
    let viewModel: ComposerViewModel
    var customWaveform: ((VoiceWaveformContext) -> AnyView)?
    @State private var pulse = false

    var body: some View {
        let theme = viewModel.resolvedTheme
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
            if viewModel.voiceRecordingGesture == .hold, !viewModel.isVoiceRecordingLocked {
                Spacer(minLength: 0)
                SlideToCancelLabel(progress: viewModel.voiceCancelProgress, theme: theme)
                Spacer(minLength: 0)
            } else {
                if let customWaveform {
                    customWaveform(VoiceWaveformContext(levels: viewModel.voiceLevels, progress: nil, isRecording: true, seek: nil))
                } else {
                    VoiceWaveformView(levels: viewModel.voiceLevels, style: theme.waveform, color: theme.colors.waveform)
                }
                if viewModel.isVoiceRecordingLocked {
                    // Locked: stop to listen before sending.
                    Button {
                        Task { await viewModel.stopVoiceRecording() }
                    } label: {
                        theme.icons.stopRecording
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.colors.destructive)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(theme.strings.stopRecording)
                }
            }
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
    var customWaveform: ((VoiceWaveformContext) -> AnyView)?

    var body: some View {
        let theme = viewModel.resolvedTheme
        let player = viewModel.voicePlayer
        HStack(spacing: 10) {
            Button {
                player.togglePlayback()
            } label: {
                (player.isPlaying ? theme.icons.pause : theme.icons.play)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.accentStyle)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? theme.strings.pause : theme.strings.play)
            if let customWaveform {
                customWaveform(VoiceWaveformContext(levels: message.waveform, progress: player.progress, isRecording: false, seek: { player.seek(to: $0) }))
            } else {
                VoiceWaveformView(
                    levels: message.waveform,
                    progress: player.progress,
                    style: theme.waveform,
                    color: theme.colors.waveform,
                    onSeek: { player.seek(to: $0) }
                )
            }
            Text(Duration.seconds(message.duration * (player.progress > 0 ? player.progress : 1)).formatted(.time(pattern: .minuteSecond)))
                .font(theme.fonts.caption)
                .foregroundStyle(theme.colors.secondaryText)
        }
        .frame(height: max(24, viewModel.style.font.lineHeight))
    }
}
#endif
