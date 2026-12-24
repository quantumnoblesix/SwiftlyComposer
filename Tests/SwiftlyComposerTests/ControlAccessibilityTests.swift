#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
@testable import SwiftlyComposer

@MainActor
@Suite struct ControlAccessibilityTests {
    private func toolbarSize(_ category: DynamicTypeSize) -> CGSize {
        let toolbar = ComposerFormattingToolbar(viewModel: ComposerViewModel()) {}.dynamicTypeSize(category)
        return UIHostingController(rootView: toolbar).sizeThatFits(in: CGSize(width: 390, height: 1000))
    }

    @Test func toolbarButtonsAreLargeEnoughToTouch() {
        let sizes = ComposerFormattingToolbar.Sizes(textScale: 1)
        #expect(sizes.touchArea == 44)
        // What is seen is as large as before.
        #expect(sizes.icon == 16)
        #expect(sizes.closeIcon == 13)
        #expect(sizes.highlight == CGSize(width: 36, height: 34))
        #expect(toolbarSize(.large).height == 44)
    }

    @Test func toolbarIconsGrowUpToAMaximum() {
        for scale in stride(from: 0.5, through: 4, by: 0.25) {
            let sizes = ComposerFormattingToolbar.Sizes(textScale: scale)
            #expect(sizes.touchArea >= 44)
            #expect(sizes.touchArea >= sizes.highlight.height)
            #expect((14...26).contains(sizes.icon))
        }
        #expect(ComposerFormattingToolbar.Sizes(textScale: 2) == ComposerFormattingToolbar.Sizes(textScale: 4))
        #expect(toolbarSize(.accessibility5).height == 50)
        #expect(toolbarSize(.xSmall).height == 44)
    }

    @Test func defaultActionsKeepTheirOrder() {
        #expect(ComposerFormattingToolbar.defaultActions == [
            .bold, .italic, .underline, .strikethrough, .inlineCode, .link,
            .unorderedList, .orderedList, .indent, .unindent, .quote, .codeBlock,
            .heading1, .heading2, .heading3, .spoiler,
        ])
    }

    @Test func expandHandleReachesAboveTheFieldAndNotIntoTheText() {
        let area = ComposerExpandHandle.TouchArea().path(in: CGRect(x: 0, y: 0, width: 200, height: 20)).boundingRect
        #expect(area == CGRect(x: 0, y: -8, width: 200, height: 28))
    }
}
#endif
