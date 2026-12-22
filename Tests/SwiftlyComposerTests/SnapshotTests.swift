#if canImport(UIKit)
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import SwiftlyComposer

/// Renders composers to PNG files for visual review.
///
/// Images are written only when `SNAPSHOT_DIR` is set; with xcodebuild, pass
/// it as `TEST_RUNNER_SNAPSHOT_DIR=/some/folder`.
@MainActor
@Suite(.serialized) struct SnapshotTests {
    static let sample = """
    Plain, **bold**, *italic*, <u>underline</u>, ~~strike~~, `code` and a [link](https://example.org).
    - First item
      - Nested item
        - Deeper item
    - Second item

    3. Third
    4. Fourth

    > A quote
    > - with a list

    ```
    let answer = 42
    print(answer)
    ```

    Last line
    """

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func richContent(style: UIUserInterfaceStyle) throws {
        let composer = makeComposer(width: 360, style: style)
        composer.setContent(markdown: Self.sample)
        composer.insertMention(Mention(kind: .user, url: "https://matrix.to/#/@alice:x.org", displayText: "Alice"))
        try snapshot(composer, name: style == .dark ? "rich-dark" : "rich-light")
    }

    static let rightToLeftSample = """
    שלום **עולם** ו-*SwiftlyComposer*
    - פריט ראשון
      - פריט מקונן
    1. אחד
    2. שניים
    > ציטוט עם [קישור](https://example.org)

    ```
    let x = 1
    ```
    English stays left-to-right.
    - מרחבא بالعالم
    """

    @Test func rightToLeftParagraphs() throws {
        let composer = makeComposer(width: 360)
        composer.setContent(markdown: Self.rightToLeftSample)
        composer.textView.insertText("\n")
        let decoration = try #require(composer.textView.trailingDecoration)
        #expect(decoration.isRightToLeft)
        try snapshot(composer, name: "right-to-left")
    }

    @Test func customThemeAndTextMentions() throws {
        let composer = makeComposer(width: 360)
        var theme = ComposerTheme.with(font: ComposerStyle.font(named: "Georgia", size: 18))
        theme.text.mentionTextColor = .systemTeal
        theme.text.listMarkerColor = .systemTeal
        composer.theme = theme
        composer.mentionRenderer = PillMentionRenderer(appearance: .text(prefix: "@"))
        composer.setContent(markdown: "Hi **team**, see the *list*:\n- one\n- two\n")
        composer.insertMention(Mention(kind: .user, url: "https://matrix.to/#/@alice:x.org", displayText: "Alice"))
        try snapshot(composer, name: "custom-theme")
    }

    @Test func waveformStyles() throws {
        let levels: [Float] = (0..<80).map { index in
            let x = Float(index) / 80
            return min(1, abs(sin(x * 9)) * 0.7 + abs(sin(x * 23)) * 0.3)
        }
        let gallery = VStack(alignment: .leading, spacing: 10) {
            ForEach(VoiceWaveformStyle.Shape.allCases, id: \.self) { shape in
                VStack(alignment: .leading, spacing: 4) {
                    Text(shape.rawValue).font(.caption.monospaced()).foregroundStyle(.secondary)
                    HStack(spacing: 16) {
                        VoiceWaveformView(levels: levels, style: .preset(shape), color: .blue)
                        VoiceWaveformView(levels: levels, progress: 0.45, style: .preset(shape), color: .blue)
                    }
                    .frame(height: 28)
                }
            }
        }
        .padding(12)
        .frame(width: 360)
        .background(Color.white)
        let renderer = ImageRenderer(content: gallery)
        renderer.scale = 3
        let image = try #require(renderer.uiImage)
        try compare(image, name: "waveform-styles", scale: 3)
    }

    @Test func comparisonDetectsChanges() {
        func image(_ color: UIColor, dot: Bool) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
                if dot {
                    UIColor.black.setFill()
                    context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
                }
            }
        }
        #expect(Self.difference(between: image(.white, dot: false), and: image(.white, dot: false)) == 0)
        #expect(Self.difference(between: image(.white, dot: false), and: image(.white, dot: true)) > 0.01)
    }

    @Test func emptyLastListItemShowsMarker() throws {
        let composer = makeComposer(width: 360)
        composer.setContent(markdown: "1. one")
        composer.textView.insertText("\n")
        #expect(composer.textView.trailingDecoration?.marker?.string == "2.")
        try snapshot(composer, name: "empty-list-item")
    }

    private func snapshot(_ composer: ComposerViewModel, name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let textView = composer.textView
        let height = composer.textView.sizeThatFits(CGSize(width: textView.bounds.width, height: .greatestFiniteMagnitude)).height
        textView.frame.size.height = height
        textView.window?.frame.size.height = height
        if let layoutManager = textView.textLayoutManager {
            layoutManager.ensureLayout(for: layoutManager.documentRange)
            layoutManager.textViewportLayoutController.layoutViewport()
        }
        textView.layoutIfNeeded()
        textView.window?.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat(for: textView.traitCollection)
        let image = UIGraphicsImageRenderer(bounds: textView.bounds, format: format).image { context in
            UIColor.systemBackground.resolvedColor(with: textView.traitCollection).setFill()
            context.fill(textView.bounds)
            textView.layer.render(in: context.cgContext)
        }
        try compare(image, name: name, scale: Int(textView.traitCollection.displayScale), sourceLocation: sourceLocation)
    }

    private func compare(_ image: UIImage, name: String, scale: Int, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let png = try #require(image.pngData())

        let environment = ProcessInfo.processInfo.environment
        if let directory = environment["SNAPSHOT_DIR"] {
            try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }

        // References differ by iOS version and screen scale, as text rendering does.
        let os = UIDevice.current.systemVersion.split(separator: ".").first ?? "0"
        let reference = Self.referenceDirectory.appendingPathComponent("\(name)-ios\(os)@\(scale)x.png")

        if environment["SNAPSHOT_RECORD"] == "1" {
            try FileManager.default.createDirectory(at: Self.referenceDirectory, withIntermediateDirectories: true)
            try png.write(to: reference)
            return
        }
        guard let referenceImage = UIImage(contentsOfFile: reference.path) else {
            // No reference for this iOS version and scale: record one with SNAPSHOT_RECORD=1.
            if environment["SNAPSHOT_STRICT"] == "1" {
                Issue.record("Missing reference image \(reference.lastPathComponent)", sourceLocation: sourceLocation)
            }
            return
        }
        let difference = Self.difference(between: image, and: referenceImage)
        #expect(
            difference <= 0.001,
            "\(name) differs from \(reference.lastPathComponent) in \(String(format: "%.2f", difference * 100))% of pixels",
            sourceLocation: sourceLocation
        )
    }

    static let referenceDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("__Snapshots__")

    /// The fraction of pixels that differ noticeably; 1 when the sizes differ.
    static func difference(between first: UIImage, and second: UIImage) -> Double {
        guard let a = rgba(first), let b = rgba(second), a.width == b.width, a.height == b.height else { return 1 }
        var differing = 0
        for pixel in stride(from: 0, to: a.bytes.count, by: 4) {
            for channel in 0..<4 where abs(Int(a.bytes[pixel + channel]) - Int(b.bytes[pixel + channel])) > 16 {
                differing += 1
                break
            }
        }
        return Double(differing) / Double(a.width * a.height)
    }

    private static func rgba(_ image: UIImage) -> (width: Int, height: Int, bytes: [UInt8])? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (width, height, bytes) : nil
    }
}
#endif
