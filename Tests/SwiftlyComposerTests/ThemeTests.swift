#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
@testable import SwiftlyComposer

@MainActor
@Suite(.serialized) struct ThemeTests {
    private func font(at index: Int, in composer: ComposerViewModel) -> UIFont? {
        composer.textView.textStorage.attribute(.font, at: index, effectiveRange: nil) as? UIFont
    }

    @Test func customFontIsUsedForTypedAndBoldText() throws {
        let composer = makeComposer()
        composer.theme = .with(font: ComposerStyle.font(named: "Georgia", size: 18))
        composer.textView.insertText("a ")
        composer.apply(.bold)
        composer.textView.insertText("b")
        #expect(try #require(font(at: 0, in: composer)).familyName == "Georgia")
        let bold = try #require(font(at: 2, in: composer))
        #expect(bold.familyName == "Georgia")
        #expect(bold.fontDescriptor.symbolicTraits.contains(.traitBold))
        expectInSync(composer)
    }

    @Test func changingTheFontRestylesExistingText() throws {
        let composer = makeComposer()
        composer.setContent(markdown: "hello")
        composer.style.font = .systemFont(ofSize: 30)
        #expect(try #require(font(at: 0, in: composer)).pointSize == 30)
    }

    @Test func textMentionHasPrefixAndNoPadding() throws {
        let style = ComposerStyle()
        let mention = Mention(kind: .user, url: "https://matrix.to/#/@a:x.org", displayText: "Alice")
        let capsule = PillMentionRenderer().attachment(for: mention, style: style, traitCollection: .current)
        let text = PillMentionRenderer(appearance: .text(prefix: "@")).attachment(for: mention, style: style, traitCollection: .current)
        #expect(text.image?.accessibilityLabel == "@Alice")
        let textHeight = try #require(text.image?.size.height)
        let capsuleHeight = try #require(capsule.image?.size.height)
        #expect(textHeight < capsuleHeight)
    }

    @Test func formatMenuUsesThemeStrings() throws {
        let composer = makeComposer()
        var theme = composer.theme
        theme.strings.formatMenu = "Formato"
        theme.strings.bold = "Grassetto"
        composer.theme = theme
        composer.setContent(markdown: "word")
        composer.textView.selectedRange = NSRange(location: 0, length: 4)
        let range = try #require(composer.textView.selectedTextRange)
        let menu = try #require(composer.textView.editMenu(for: range, suggestedActions: []))
        let format = try #require(menu.children.compactMap { $0 as? UIMenu }.first)
        #expect(format.title == "Formato")
        #expect((format.children.first as? UIAction)?.title == "Grassetto")
    }

    // MARK: Following the app

    @Test func appFontIsUsedUntilTheThemeChoosesOne() throws {
        let composer = makeComposer()
        composer.setContent(markdown: "hello `code`")
        composer.environmentFont = ComposerStyle.font(named: "Georgia", size: 21)
        let text = try #require(font(at: 0, in: composer))
        #expect(text.familyName == "Georgia")
        #expect(composer.resolvedTheme.fonts != ComposerTheme.Fonts())
        let code = try #require(font(at: 7, in: composer))
        #expect(abs(code.pointSize - text.pointSize * 0.94) < 0.01)

        composer.style.font = .systemFont(ofSize: 30)
        #expect(try #require(font(at: 0, in: composer)).pointSize == 30)
        composer.environmentFont = ComposerStyle.font(named: "Georgia", size: 12)
        #expect(try #require(font(at: 0, in: composer)).pointSize == 30)
    }

    @Test func chosenChromeFontsAreKept() {
        var theme = ComposerTheme()
        theme.fonts.caption = .largeTitle
        let resolved = theme.resolved(environmentFont: .systemFont(ofSize: 40))
        #expect(resolved.fonts.caption == .largeTitle)
        #expect(resolved.text.font.pointSize == 40)
    }

    @Test func swiftUIFontIsReadFromTheEnvironment() throws {
        var environment = EnvironmentValues()
        #expect(environment.composerAppFont == nil)
        environment.font = .custom("Georgia", size: 20)
        if #available(iOS 26.0, *) {
            let font = try #require(environment.composerAppFont)
            #expect(font.familyName == "Georgia")
        } else {
            #expect(environment.composerAppFont == nil)
        }
    }

    @Test func defaultThemeAppliesToNewComposers() {
        let saved = ComposerTheme.default
        defer { ComposerTheme.default = saved }
        var theme = ComposerTheme.standard
        theme.strings.send = "Invia"
        theme.colors.accent = .orange
        ComposerTheme.default = theme
        let composer = ComposerViewModel()
        #expect(composer.theme.strings.send == "Invia")
        #expect(composer.theme.colors.accent == .orange)
        #expect(ComposerTheme.standard.colors.accent == nil)
    }
}
#endif
