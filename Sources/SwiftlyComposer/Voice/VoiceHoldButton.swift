#if canImport(UIKit)
import SwiftUI

/// The microphone button in hold mode: hold to record, release to send,
/// slide left to cancel, slide up to lock. A simple tap starts a hands-free
/// (locked) recording.
struct VoiceHoldButton: View {
    let viewModel: ComposerViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The app's own look for the button, from ``ComposerBar/recordButton(_:)``.
    var customLabel: ((VoiceRecordButtonState) -> AnyView)?

    @State private var isHolding = false
    @State private var startedAt = Date.distantPast
    @State private var translation: CGSize = .zero
    /// The drag already cancelled or locked; ignore it until the finger lifts.
    @State private var isDragFinished = false
    /// A tap ended before recording could start (e.g. during the permission prompt): lock once it starts.
    @State private var locksWhenStarted = false
    /// Shows the hold controls once the press outlasts a tap.
    @State private var holdTimer: Task<Void, Never>?

    /// Shorter presses are taps, which record hands-free.
    static let tapDuration: TimeInterval = 0.35

    static let cancelDistance: CGFloat = 120
    static let lockDistance: CGFloat = 70

    var body: some View {
        let theme = viewModel.resolvedTheme
        let size = theme.metrics.buttonSize
        let level = CGFloat(viewModel.voiceLevels.last ?? 0)
        // The hold look waits until the press is longer than a tap.
        let showsHold = isHolding && viewModel.isVoiceHoldShown

        ZStack {
            if showsHold, customLabel == nil {
                // A ring that breathes with the input level.
                Circle()
                    .fill(theme.accentStyle(opacity: 0.22))
                    .frame(width: size * 2.2, height: size * 2.2)
                    .scaleEffect(reduceMotion ? 1 : 0.8 + level * 0.6)
                    .animation(.easeOut(duration: 0.12), value: level)
                    .transition(.composerPop(0.2, reduceMotion: reduceMotion))
            }
            Group {
                if let customLabel {
                    customLabel(VoiceRecordButtonState(
                        isHolding: showsHold,
                        level: viewModel.voiceLevels.last ?? 0,
                        lockProgress: viewModel.voiceLockProgress,
                        cancelProgress: viewModel.voiceCancelProgress
                    ))
                } else if showsHold {
                    theme.icons.voice
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(theme.colors.onAccent)
                        .frame(width: size, height: size)
                        .background(theme.accentStyle, in: Circle())
                } else {
                    CircleIcon(image: theme.icons.voice, theme: theme)
                }
            }
            .scaleEffect(showsHold && customLabel == nil ? 1.6 : 1)
        }
        .frame(width: size, height: size)
        .offset(x: showsHold ? min(0, translation.width) : 0, y: showsHold ? min(0, translation.height) * 0.5 : 0)
        .overlay(alignment: .top) {
            if showsHold {
                LockIndicator(progress: viewModel.voiceLockProgress, theme: theme)
                    .alignmentGuide(.top) { $0[.bottom] + size * 0.9 }
                    .transition(.composerRise(reduceMotion: reduceMotion))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.65).reduced(reduceMotion), value: showsHold)
        .contentShape(Circle())
        .gesture(holdGesture)
        .accessibilityElement()
        .accessibilityLabel(theme.strings.recordVoice)
        .accessibilityHint(theme.strings.holdToRecord)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            // VoiceOver can't hold and slide: toggle a locked recording instead.
            Task {
                await viewModel.startVoiceRecording()
                viewModel.lockVoiceRecording()
            }
        }
    }

    private var holdGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if !isHolding, !isDragFinished {
                    begin()
                }
                guard isHolding else { return }
                guard !viewModel.isVoiceRecordingHandsFree else {
                    // Paused by a phone call under the finger: sliding must not delete it.
                    isHolding = false
                    isDragFinished = true
                    translation = .zero
                    return
                }
                translation = value.translation
                // Sliding before the tap time is up is a hold, too.
                if !viewModel.isVoiceHoldShown, hypot(value.translation.width, value.translation.height) > 12 {
                    showHold()
                }
                viewModel.voiceCancelProgress = min(1, max(0, -value.translation.width / Self.cancelDistance))
                viewModel.voiceLockProgress = min(1, max(0, -value.translation.height / Self.lockDistance))
                if viewModel.voiceCancelProgress >= 1 {
                    cancel()
                } else if viewModel.voiceLockProgress >= 1 {
                    lock()
                }
            }
            .onEnded { _ in
                defer { isDragFinished = false }
                guard isHolding else { return }
                isHolding = false
                translation = .zero
                let wasShown = viewModel.isVoiceHoldShown
                hideHold()
                // Paused by a phone call, or stopped at the maximum duration: nothing is held any more.
                guard !viewModel.isVoiceRecordingHandsFree else { return }
                if !wasShown, Date.now.timeIntervalSince(startedAt) < Self.tapDuration {
                    // A tap: keep recording hands-free.
                    if viewModel.voiceState == .recording {
                        viewModel.lockVoiceRecording()
                    } else {
                        locksWhenStarted = true
                    }
                } else {
                    Task { await viewModel.sendHeldVoiceRecording() }
                }
            }
    }

    private func showHold() {
        holdTimer?.cancel()
        viewModel.isVoiceHoldShown = true
    }

    private func hideHold() {
        holdTimer?.cancel()
        viewModel.isVoiceHoldShown = false
    }

    private func begin() {
        isHolding = true
        startedAt = .now
        translation = .zero
        holdTimer = Task {
            try? await Task.sleep(for: .seconds(Self.tapDuration))
            if !Task.isCancelled, isHolding, !viewModel.isVoiceRecordingHandsFree { viewModel.isVoiceHoldShown = true }
        }
        Task {
            await viewModel.startVoiceRecording()
            if locksWhenStarted {
                locksWhenStarted = false
                viewModel.lockVoiceRecording()
            } else if !isHolding, !viewModel.isVoiceRecordingLocked, viewModel.voiceState == .recording {
                // Released or cancelled before recording could start, e.g. during the permission prompt.
                viewModel.deleteVoiceRecording()
            }
        }
    }

    private func cancel() {
        hideHold()
        isHolding = false
        isDragFinished = true
        translation = .zero
        viewModel.deleteVoiceRecording()
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    private func lock() {
        hideHold()
        isHolding = false
        isDragFinished = true
        translation = .zero
        viewModel.lockVoiceRecording()
    }
}

/// The tall capsule above the microphone, like WhatsApp's: a lock and an
/// arrow pointing up. It shortens and the lock lights up as the finger slides up.
struct LockIndicator: View {
    let progress: CGFloat
    let theme: ComposerTheme
    @State private var nudge = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let size = theme.metrics.buttonSize
        VStack(spacing: 6) {
            theme.icons.lockRecording
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(progress > 0.6 ? theme.accentStyle : AnyShapeStyle(Color.primary.opacity(0.75)))
            Image(systemName: "chevron.up")
                .font(.system(size: size * 0.32, weight: .semibold))
                .foregroundStyle(theme.colors.secondaryText)
                .offset(y: nudge ? -4 : 2)
                .opacity(1 - progress)
                .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: nudge)
            Spacer(minLength: 0)
        }
        .padding(.top, size * 0.35)
        .frame(width: size * 1.1, height: size * (3 - progress * 1.4))
        .composerSurface(theme.surface, in: Capsule())
        .animation(.easeOut(duration: 0.1), value: progress)
        .onAppear { nudge = !reduceMotion }
        .accessibilityHidden(true)
    }
}

/// "‹ Slide to cancel", sliding and fading with the finger.
struct SlideToCancelLabel: View {
    let progress: CGFloat
    let theme: ComposerTheme
    @State private var nudge = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "chevron.left")
                .font(.system(size: 12, weight: .bold))
                .offset(x: nudge ? -4 : 0)
                .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: nudge)
            Text(theme.strings.slideToCancel)
        }
        .font(theme.fonts.caption)
        .foregroundStyle(theme.colors.secondaryText)
        .opacity(1 - progress)
        .offset(x: -progress * 40)
        .onAppear { nudge = !reduceMotion }
    }
}
#endif
