import Testing
@testable import ComposerCore

/// Documents that mix spoilers, headings and custom emoji at random, from fixed seeds.
@Suite struct RichContentRoundTripTests {
    private struct Generator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state ^ (state >> 29)
        }
    }

    private static func document(seed: UInt64) -> Document {
        var random = Generator(state: seed &* 0x9E3779B97F4A7C15)
        let words = ["a", "b||c", "|", "||", "#", "x # y", "|||", "\\", "\\|", "1.", ":p:", "e e", "<i>", "&", "&amp;"]
        let containers: [[BlockContainer]] = [[], [], [.quote], [.list(.unordered)], [.quote, .list(.unordered)]]
        return Document(paragraphs: (0..<Int.random(in: 1...4, using: &random)).map { _ in
            var inlines: [Inline] = []
            for _ in 0..<Int.random(in: 1...5, using: &random) {
                let spoilers = [nil, nil, Spoiler(), Spoiler(reason: "r | \"q\" \\|")]
                var inline: Inline = switch Int.random(in: 0..<6, using: &random) {
                case 0: .customEmoji(CustomEmoji(shortcode: "p", url: "mxc://x.org/p"))
                default: .text(words.randomElement(using: &random)!, TextStyle(link: Int.random(in: 0..<6, using: &random) == 0 ? "https://x.org" : nil))
                }
                inline.spoiler = spoilers.randomElement(using: &random)!
                inlines.append(inline)
            }
            return Paragraph(
                containers: containers.randomElement(using: &random)!,
                headingLevel: [nil, nil, 1, 3].randomElement(using: &random)!,
                inlines: inlines
            )
        })
    }

    @Test(arguments: 0..<20)
    func htmlAndMarkdown(batch: UInt64) {
        for seed in (batch * 100)..<(batch * 100 + 100) {
            let doc = Self.document(seed: seed)
            #expect(Document(html: doc.html) == doc, "seed \(seed): \(doc.html)")
            #expect(Document(markdown: doc.markdown) == doc, "seed \(seed): \(doc.markdown)")
        }
    }
}
