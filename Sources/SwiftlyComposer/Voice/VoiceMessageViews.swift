#if canImport(UIKit)
import SwiftUI

/// The row shown in the field while holding the microphone: a blinking
/// microphone, the timer and "‹ Slide to cancel".
struct VoiceRecordingRow: View {
    let viewModel: ComposerViewModel
    @State private var blink = false

    var body: some View {
        let theme = viewModel.resolvedTheme
        let elapsed = Duration.seconds(viewModel.voiceElapsed).formatted(.time(pattern: .minuteSecond))
        HStack(spacing: 10) {
            theme.icons.voice
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(theme.colors.destructive)
                .opacity(blink ? 0.2 : 1)
                .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: blink)
                .onAppear { blink = true }
            Text(elapsed)
                .font(theme.fonts.timer)
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
                .animation(.snappy, value: elapsed)
            Spacer(minLength: 0)
            SlideToCancelLabel(progress: viewModel.voiceCancelProgress, theme: theme)
            Spacer(minLength: 0)
        }
        .frame(height: viewModel.style.font.lineHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(theme.strings.recordVoice)
        .accessibilityValue(elapsed)
    }
}

/// Hands-free recording, like WhatsApp: a capsule with the timer and the live
/// waveform (or a player while paused) above a row with delete, pause or
/// continue, and send.
struct VoiceSessionView: View {
    let viewModel: ComposerViewModel
    var customWaveform: ((VoiceWaveformContext) -> AnyView)?
    var capsuleAccessory: (() -> AnyView)?
    var sendOptions: [ComposerSendOption] = []
    let sendButton: (ComposerSendButton.Configuration) -> AnyView
    /// Shared with the bar, so the field and its buttons turn into the capsule and these buttons.
    var morph: Namespace.ID?
    /// The capsule's content fades in once its surface has started to morph.
    @State private var isContentShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let theme = viewModel.resolvedTheme
        VStack(spacing: theme.isUnified ? 2 : theme.metrics.spacing + 4) {
            capsule(theme: theme)
                .disabled(viewModel.isSendingVoiceMessage)
            if viewModel.voiceTranscriber != nil {
                switch viewModel.voiceState {
                case .paused, .preview:
                    VoiceTranscriptionRow(viewModel: viewModel, theme: theme)
                        .disabled(viewModel.isSendingVoiceMessage)
                        .transition(.opacity)
                case .idle, .recording:
                    EmptyView()
                }
            }
            HStack(spacing: 0) {
                Button { viewModel.deleteVoiceRecording() } label: {
                    CircleIcon(image: theme.icons.deleteRecording, theme: theme, tint: theme.colors.destructive)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(theme.strings.deleteRecording)
                .disabled(viewModel.isSendingVoiceMessage)
                .composerMorph(.leading, in: morph)
                Spacer(minLength: 0)
                centerButton(theme: theme)
                Spacer(minLength: 0)
                Group {
                    if viewModel.isSendingVoiceMessage {
                        ProgressView()
                            .frame(width: theme.metrics.buttonSize, height: theme.metrics.buttonSize)
                    } else {
                        sendButton(ComposerSendButton.Configuration(
                            isEnabled: viewModel.isSendingAllowed,
                            isEditing: false,
                            send: { Task { await viewModel.stopAndSendVoiceRecording() } },
                            options: sendOptions,
                            deliver: deliver
                        ))
                    }
                }
                .composerMorph(.trailing, in: morph)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8).reduced(reduceMotion), value: viewModel.voiceState)
    }

    /// Sends silently or later, if the app is told about it.
    private var deliver: (@MainActor (ComposerDelivery) -> Void)? {
        guard viewModel.canDeliver else { return nil }
        return { delivery in Task { await viewModel.stopAndSendVoiceRecording(delivery) } }
    }

    @ViewBuilder
    private func capsule(theme: ComposerTheme) -> some View {
        HStack(spacing: 12) {
            switch viewModel.voiceState {
            case .recording, .idle:
                let elapsed = Duration.seconds(viewModel.voiceElapsed).formatted(.time(pattern: .minuteSecond))
                Text(elapsed)
                    .font(theme.fonts.timer)
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: elapsed)
                    .accessibilityLabel(theme.strings.recordVoice)
                    .accessibilityValue(elapsed)
                waveform(levels: viewModel.voiceLevels, progress: nil, seek: nil, theme: theme)
            case .paused(let message), .preview(let message):
                player(for: message, theme: theme)
            }
            if let capsuleAccessory {
                capsuleAccessory()
            }
        }
        .opacity(isContentShown ? 1 : 0)
        .scaleEffect(isContentShown || reduceMotion ? 1 : 0.94, anchor: .leading)
        .onAppear {
            withAnimation(.easeOut(duration: 0.28).delay(0.14)) { isContentShown = true }
        }
        .padding(.horizontal, theme.isUnified ? 10 : 16)
        .frame(height: theme.metrics.buttonSize * (theme.isUnified ? 1.1 : 1.3))
        .composerMorphingSurface(theme.partSurface, in: Capsule(), id: .surface, namespace: morph)
        .overlay {
            if let border = theme.colors.fieldBorder, !theme.isUnified {
                Capsule().strokeBorder(border, lineWidth: 0.5)
            }
        }
    }

    @ViewBuilder
    private func player(for message: VoiceMessage, theme: ComposerTheme) -> some View {
        let player = viewModel.voicePlayer
        Button {
            player.togglePlayback()
        } label: {
            (player.isPlaying ? theme.icons.pause : theme.icons.play)
                .font(.system(size: 17, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(theme.accentStyle)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.isPlaying ? theme.strings.pause : theme.strings.play)
        waveform(levels: message.waveform, progress: player.progress, seek: { player.seek(to: $0) }, theme: theme)
        Text(Duration.seconds(player.progress > 0 ? message.duration * player.progress : message.duration).formatted(.time(pattern: .minuteSecond)))
            .font(theme.fonts.caption)
            .foregroundStyle(theme.colors.secondaryText)
    }

    @ViewBuilder
    private func waveform(levels: [Float], progress: Double?, seek: ((Double) -> Void)?, theme: ComposerTheme) -> some View {
        Group {
            if let customWaveform {
                customWaveform(VoiceWaveformContext(levels: levels, progress: progress, isRecording: progress == nil, seek: seek))
            } else {
                VoiceWaveformView(
                    levels: levels,
                    progress: progress,
                    style: theme.waveform,
                    color: theme.colors.waveform,
                    isLive: progress == nil,
                    onSeek: seek
                )
            }
        }
        .frame(height: 26)
    }

    @ViewBuilder
    private func centerButton(theme: ComposerTheme) -> some View {
        switch viewModel.voiceState {
        case .recording:
            let pauses = viewModel.canPauseVoiceRecording
            Button {
                Task { await viewModel.pauseVoiceRecording() }
            } label: {
                CircleIcon(
                    image: pauses ? theme.icons.pauseRecording : theme.icons.stopRecording,
                    theme: theme,
                    tint: pauses ? .primary : theme.colors.destructive
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(pauses ? theme.strings.pauseRecording : theme.strings.stopRecording)
            .transition(.composerPop(0.5, reduceMotion: reduceMotion))
        case .paused:
            Button {
                Task { await viewModel.resumeVoiceRecording() }
            } label: {
                CircleIcon(image: theme.icons.resumeRecording, theme: theme, tint: theme.colors.destructive)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(theme.strings.resumeRecording)
            .transition(.composerPop(0.5, reduceMotion: reduceMotion))
        case .preview, .idle:
            Color.clear.frame(width: theme.metrics.buttonSize, height: theme.metrics.buttonSize)
        }
    }
}

/// Offers to transcribe the recording, then shows its text or why there is none.
private struct VoiceTranscriptionRow: View {
    let viewModel: ComposerViewModel
    let theme: ComposerTheme

    var body: some View {
        let strings = theme.strings.transcription
        HStack(spacing: 10) {
            switch viewModel.voiceTranscription {
            case .none:
                button(strings.transcribe) { viewModel.transcribeVoiceRecording() }
            case .transcribing:
                progress(strings.transcribing)
            case .downloading:
                progress(strings.downloading)
            case .finished(let text):
                label(text)
                    .foregroundStyle(.primary)
            case .failed(let error):
                label(strings.message(for: error) ?? strings.failed)
                    .foregroundStyle(theme.colors.secondaryText)
                switch error {
                case .modelNotInstalled:
                    button(strings.download) { viewModel.downloadVoiceTranscriptionLanguage() }
                case .unavailable, .missingUsageDescription:
                    EmptyView()
                case .permissionDenied, .noSpeech, .failed:
                    button(strings.transcribe) { viewModel.transcribeVoiceRecording() }
                }
            }
        }
        .font(theme.fonts.caption)
        .frame(maxWidth: .infinity, minHeight: 44)
        .padding(.horizontal, 12)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .lineLimit(4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func progress(_ title: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(title).foregroundStyle(theme.colors.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
                .foregroundStyle(theme.accentStyle)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
#endif
