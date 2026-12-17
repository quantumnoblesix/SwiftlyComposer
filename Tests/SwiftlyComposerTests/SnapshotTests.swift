#if canImport(UIKit)
import Foundation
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

    @Test func emptyLastListItemShowsMarker() throws {
        let composer = makeComposer(width: 360)
        composer.setContent(markdown: "1. one")
        composer.textView.insertText("\n")
        #expect(composer.textView.trailingDecoration?.marker?.string == "2.")
        try snapshot(composer, name: "empty-list-item")
    }

    private func snapshot(_ composer: ComposerViewModel, name: String) throws {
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

        guard let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] else { return }
        let format = UIGraphicsImageRendererFormat(for: textView.traitCollection)
        let image = UIGraphicsImageRenderer(bounds: textView.bounds, format: format).image { context in
            UIColor.systemBackground.resolvedColor(with: textView.traitCollection).setFill()
            context.fill(textView.bounds)
            textView.layer.render(in: context.cgContext)
        }
        let url = URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")
        try #require(image.pngData()).write(to: url)
    }
}
#endif
