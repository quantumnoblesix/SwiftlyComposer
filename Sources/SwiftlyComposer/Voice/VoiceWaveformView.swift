#if canImport(UIKit)
import SwiftUI

/// Draws a waveform style of your own; see ``VoiceWaveformStyle/init(renderer:color:playedColor:unplayedOpacity:)``.
///
/// ```swift
/// struct HeartbeatRenderer: VoiceWaveformRenderer {
///     func draw(_ waveform: VoiceWaveformRenderContext, in context: inout GraphicsContext) {
///         for (index, level) in waveform.levels(count: 40).enumerated() { … }
///     }
/// }
///
/// extension VoiceWaveformStyle {
///     static let heartbeat = VoiceWaveformStyle(renderer: HeartbeatRenderer())
/// }
/// theme.waveform = .heartbeat
/// ```
public protocol VoiceWaveformRenderer: Sendable {
    func draw(_ waveform: VoiceWaveformRenderContext, in context: inout GraphicsContext)
}

/// What a ``VoiceWaveformRenderer`` draws.
public struct VoiceWaveformRenderContext {
    /// Levels between 0 and 1, oldest first.
    public let allLevels: [Float]
    /// Playback position between 0 and 1, or `nil` while recording (draw everything as played).
    public let progress: Double?
    /// Whether the newest levels belong at the right edge, scrolling older ones out (recording).
    public let isLive: Bool
    public let style: VoiceWaveformStyle
    /// The style's colour, or the theme's waveform colour.
    public let color: Color
    public let size: CGSize

    /// `count` levels fitted to the width: the newest ones while live, all of them averaged otherwise.
    public func levels(count: Int) -> [Float] {
        isLive ? VoiceWaveformView.scroll(allLevels, to: count) : VoiceWaveformView.resample(allLevels, to: count)
    }

    /// Whether a point at `x` has been played.
    public func isPlayed(x: CGFloat) -> Bool {
        progress.map { x <= size.width * $0 } ?? true
    }
}

/// How voice-message waveforms are drawn, set with ``ComposerTheme/waveform``.
/// Six shapes are built in; add your own with ``init(renderer:color:playedColor:unplayedOpacity:)``.
public struct VoiceWaveformStyle: Sendable {
    public enum Shape: String, CaseIterable, Hashable, Sendable {
        /// Rounded bars centred vertically, like WhatsApp.
        case bars
        /// Rounded bars rising from the bottom, like Telegram.
        case bottomBars
        /// A smooth line swinging around the centre.
        case line
        /// A filled, mirrored outline of the levels.
        case envelope
        /// Columns of dots, like an equalizer.
        case dots
        /// Thin bars from the bottom with a vertical gradient.
        case spectrum
    }

    public var shape: Shape
    /// Width of bars and size of dots.
    public var barWidth: CGFloat
    /// Space between bars, dots and line points.
    public var spacing: CGFloat
    /// Corner radius of bars; `nil` rounds them fully.
    public var cornerRadius: CGFloat?
    /// Height of silence, as a fraction of the view's height.
    public var minimumLevel: CGFloat
    /// Stroke width of ``Shape/line``.
    public var lineWidth: CGFloat
    /// Colour of the waveform; the theme's waveform colour when `nil`.
    public var color: Color?
    /// Colour of the part already played; ``color`` when `nil`.
    public var playedColor: Color?
    /// Opacity of the part not played yet.
    public var unplayedOpacity: Double
    /// Top-to-bottom colours of ``Shape/spectrum`` (and of bars when set).
    public var gradient: [Color]?
    /// Draws the waveform instead of ``shape`` when set.
    public var renderer: (any VoiceWaveformRenderer)?

    public init(
        shape: Shape = .bars,
        barWidth: CGFloat = 2.5,
        spacing: CGFloat = 2,
        cornerRadius: CGFloat? = nil,
        minimumLevel: CGFloat = 0.12,
        lineWidth: CGFloat = 2,
        color: Color? = nil,
        playedColor: Color? = nil,
        unplayedOpacity: Double = 0.35,
        gradient: [Color]? = nil
    ) {
        self.shape = shape
        self.barWidth = barWidth
        self.spacing = spacing
        self.cornerRadius = cornerRadius
        self.minimumLevel = minimumLevel
        self.lineWidth = lineWidth
        self.color = color
        self.playedColor = playedColor
        self.unplayedOpacity = unplayedOpacity
        self.gradient = gradient
    }

    /// A style drawn by your own renderer; the other properties are passed to it.
    public init(renderer: any VoiceWaveformRenderer, color: Color? = nil, playedColor: Color? = nil, unplayedOpacity: Double = 0.35) {
        self.init(color: color, playedColor: playedColor, unplayedOpacity: unplayedOpacity)
        self.renderer = renderer
    }

    public static let bars = VoiceWaveformStyle()
    public static let bottomBars = VoiceWaveformStyle(shape: .bottomBars, barWidth: 3, spacing: 2, minimumLevel: 0.1)
    public static let line = VoiceWaveformStyle(shape: .line, spacing: 4, lineWidth: 2)
    public static let envelope = VoiceWaveformStyle(shape: .envelope, spacing: 3, minimumLevel: 0.06)
    public static let dots = VoiceWaveformStyle(shape: .dots, barWidth: 3, spacing: 1.5)
    public static let spectrum = VoiceWaveformStyle(shape: .spectrum, barWidth: 1.5, spacing: 1.5, minimumLevel: 0.05)

    /// One preset per shape.
    public static func preset(_ shape: Shape) -> VoiceWaveformStyle {
        switch shape {
        case .bars: .bars
        case .bottomBars: .bottomBars
        case .line: .line
        case .envelope: .envelope
        case .dots: .dots
        case .spectrum: .spectrum
        }
    }
}

/// What a custom waveform view receives; see ``ComposerBar/voiceWaveform(_:)``.
public struct VoiceWaveformContext {
    /// Levels between 0 and 1, oldest first. While recording, the most recent input.
    public let levels: [Float]
    /// Playback position between 0 and 1 in the preview, `nil` while recording.
    public let progress: Double?
    public let isRecording: Bool
    /// Seeks the preview to a position between 0 and 1; `nil` while recording.
    public let seek: ((Double) -> Void)?
}

/// Draws levels between 0 and 1 in a ``VoiceWaveformStyle``, with optional
/// playback progress and dragging to seek.
public struct VoiceWaveformView: View {
    private let levels: [Float]
    private let progress: Double?
    private let style: VoiceWaveformStyle
    private let color: Color
    private let onSeek: ((Double) -> Void)?
    private let isLive: Bool

    /// - Parameters:
    ///   - levels: Levels between 0 and 1, oldest first.
    ///   - progress: Playback position between 0 and 1, or `nil` to draw everything as played.
    ///   - style: How to draw the levels.
    ///   - color: Used when the style has no colour of its own.
    ///   - onSeek: Called with a position between 0 and 1 while dragging; `nil` disables seeking.
    ///   - isLive: Draws the newest levels at the right edge and scrolls older ones
    ///     out to the left, as while recording, instead of fitting all levels.
    public init(levels: [Float], progress: Double? = nil, style: VoiceWaveformStyle = .bars, color: Color = .primary, isLive: Bool = false, onSeek: ((Double) -> Void)? = nil) {
        self.levels = levels
        self.progress = progress
        self.style = style
        self.color = color
        self.onSeek = onSeek
        self.isLive = isLive
    }

    public var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                Self.draw(levels: levels, progress: progress, style: style, color: color, isLive: isLive, in: &context, size: size)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    onSeek?(min(1, max(0, value.location.x / max(1, proxy.size.width))))
                },
                including: onSeek == nil ? .none : .all
            )
        }
        .accessibilityHidden(true)
    }

    // MARK: - Drawing

    static func draw(levels: [Float], progress: Double?, style: VoiceWaveformStyle, color: Color, isLive: Bool = false, in context: inout GraphicsContext, size: CGSize) {
        if let renderer = style.renderer {
            let waveform = VoiceWaveformRenderContext(allLevels: levels, progress: progress, isLive: isLive, style: style, color: style.color ?? color, size: size)
            renderer.draw(waveform, in: &context)
            return
        }
        let resample: ([Float], Int) -> [Float] = { levels, count in
            isLive ? Self.scroll(levels, to: count) : Self.resample(levels, to: count)
        }
        let base = style.color ?? color
        let played = style.playedColor ?? base
        let unplayed = base.opacity(progress == nil ? 1 : style.unplayedOpacity)
        let progressX = progress.map { size.width * $0 }

        switch style.shape {
        case .line, .envelope:
            let step = max(2, style.spacing)
            let count = max(2, Int(size.width / step) + 1)
            let samples = resample(levels, count)
            let path = style.shape == .line
                ? linePath(samples, style: style, size: size)
                : envelopePath(samples, style: style, size: size)
            let shading: (Color) -> GraphicsContext.Shading = { .color($0) }
            func paint(_ color: Color, in context: inout GraphicsContext) {
                if style.shape == .line {
                    context.stroke(path, with: shading(color), style: StrokeStyle(lineWidth: style.lineWidth, lineCap: .round, lineJoin: .round))
                } else {
                    context.fill(path, with: shading(color))
                }
            }
            paint(progress == nil ? played : unplayed, in: &context)
            if let progressX, progressX > 0 {
                var playedContext = context
                playedContext.clip(to: Path(CGRect(x: 0, y: 0, width: progressX, height: size.height)))
                paint(played, in: &playedContext)
            }

        case .bars, .bottomBars, .spectrum:
            let pitch = style.barWidth + style.spacing
            let count = max(1, Int((size.width + style.spacing) / pitch))
            let samples = resample(levels, count)
            let radius = style.cornerRadius ?? style.barWidth / 2
            let gradient = style.gradient ?? (style.shape == .spectrum ? [base, base.opacity(0.25)] : nil)
            for (index, level) in samples.enumerated() {
                let height = max(style.minimumLevel, CGFloat(level)) * size.height
                let x = CGFloat(index) * pitch
                let y = style.shape == .bars ? (size.height - height) / 2 : size.height - height
                let rect = CGRect(x: x, y: y, width: style.barWidth, height: height)
                let isPlayed = progressX.map { x + style.barWidth / 2 <= $0 } ?? true
                let path = Path(roundedRect: rect, cornerRadius: min(radius, style.barWidth / 2))
                if let gradient {
                    var barContext = context
                    barContext.opacity = isPlayed ? 1 : style.unplayedOpacity
                    barContext.fill(path, with: .linearGradient(
                        Gradient(colors: gradient),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: size.height)
                    ))
                } else {
                    context.fill(path, with: .color(isPlayed ? played : unplayed))
                }
            }

        case .dots:
            let pitch = style.barWidth + style.spacing
            let columns = max(1, Int((size.width + style.spacing) / pitch))
            let rows = max(1, Int((size.height + style.spacing) / pitch))
            let samples = resample(levels, columns)
            for (column, level) in samples.enumerated() {
                let lit = max(1, Int((max(style.minimumLevel, CGFloat(level)) * CGFloat(rows)).rounded()))
                let x = CGFloat(column) * pitch
                let isPlayed = progressX.map { x + style.barWidth / 2 <= $0 } ?? true
                let top = (size.height - CGFloat(lit) * pitch + style.spacing) / 2
                for row in 0..<lit {
                    let rect = CGRect(x: x, y: top + CGFloat(row) * pitch, width: style.barWidth, height: style.barWidth)
                    context.fill(Path(ellipseIn: rect), with: .color(isPlayed ? played : unplayed))
                }
            }
        }
    }

    /// A line through the samples that swings above and below the centre.
    static func linePath(_ samples: [Float], style: VoiceWaveformStyle, size: CGSize) -> Path {
        let mid = size.height / 2
        let usable = (size.height - style.lineWidth) / 2
        let points = samples.enumerated().map { index, level -> CGPoint in
            let amplitude = max(style.minimumLevel, CGFloat(level)) * usable
            let x = CGFloat(index) / CGFloat(max(1, samples.count - 1)) * size.width
            return CGPoint(x: x, y: mid + (index.isMultiple(of: 2) ? -amplitude : amplitude))
        }
        return smoothPath(through: points)
    }

    /// A closed outline: the levels above the centre and mirrored below.
    static func envelopePath(_ samples: [Float], style: VoiceWaveformStyle, size: CGSize) -> Path {
        let mid = size.height / 2
        let last = samples.count - 1
        let top = samples.enumerated().map { index, level -> CGPoint in
            let x = CGFloat(index) / CGFloat(max(1, last)) * size.width
            // Taper the first and last few points so the outline ends in a point.
            let taper = min(1, CGFloat(min(index, last - index)) / 3)
            return CGPoint(x: x, y: mid - max(style.minimumLevel, CGFloat(level)) * mid * taper)
        }
        let bottom = top.reversed().map { CGPoint(x: $0.x, y: 2 * mid - $0.y) }
        var path = smoothPath(through: top)
        path.addLine(to: bottom[0])
        path.addPath(smoothPath(through: bottom, continuing: true))
        path.closeSubpath()
        return path
    }

    /// Joins points with quadratic curves through their midpoints.
    static func smoothPath(through points: [CGPoint], continuing: Bool = false) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        if !continuing { path.move(to: first) }
        guard points.count > 1 else { return path }
        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let midpoint = CGPoint(x: (previous.x + current.x) / 2, y: (previous.y + current.y) / 2)
            path.addQuadCurve(to: midpoint, control: previous)
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    /// The newest `count` levels, padded on the left while there are fewer.
    nonisolated static func scroll(_ levels: [Float], to count: Int) -> [Float] {
        if levels.count <= count { return Array(repeating: 0, count: count - levels.count) + levels }
        return Array(levels.suffix(count))
    }

    /// Picks `count` levels; short lists are padded on the left so live input scrolls in from the right.
    nonisolated static func resample(_ levels: [Float], to count: Int) -> [Float] {
        if levels.count <= count { return Array(repeating: 0, count: count - levels.count) + levels }
        return Waveform.downsample(levels, to: count)
    }
}
#endif
