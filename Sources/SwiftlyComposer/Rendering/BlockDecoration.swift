#if canImport(UIKit)
import UIKit

extension NSAttributedString.Key {
    /// The ``BlockDecoration`` of a paragraph: list marker, quote bars, code backgrounds.
    static let blockDecoration = NSAttributedString.Key("SwiftlyComposer.blockDecoration")
}

/// What is drawn around a paragraph's text: its list marker, the side bars of
/// the quotes it is in, and code-block or quote backgrounds. Markers and
/// decorations are drawn, never inserted as characters, so text offsets
/// always match the model's.
final class BlockDecoration: NSObject {
    struct Bar: Equatable {
        var x: CGFloat
        var width: CGFloat
        var color: UIColor
        /// Whether the block continues below, so the bar overlaps the next line.
        var continues: Bool
    }

    struct Background: Equatable {
        var x: CGFloat
        var color: UIColor
        var cornerRadius: CGFloat
        var roundsTop: Bool
        var roundsBottom: Bool
    }

    let marker: NSAttributedString?
    /// Where the marker ends; it is drawn right-aligned in the list indent.
    let markerTrailingX: CGFloat
    let bars: [Bar]
    let backgrounds: [Background]
    /// Positions are measured from the leading edge, which is the right edge
    /// of a right-to-left paragraph.
    let isRightToLeft: Bool

    init(marker: NSAttributedString?, markerTrailingX: CGFloat, bars: [Bar], backgrounds: [Background], isRightToLeft: Bool = false) {
        self.marker = marker
        self.markerTrailingX = markerTrailingX
        self.bars = bars
        self.backgrounds = backgrounds
        self.isRightToLeft = isRightToLeft
    }

    var isEmpty: Bool { marker == nil && bars.isEmpty && backgrounds.isEmpty }

    static let overlap: CGFloat = 1

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? BlockDecoration else { return false }
        return marker == other.marker && markerTrailingX == other.markerTrailingX
            && bars == other.bars && backgrounds == other.backgrounds && isRightToLeft == other.isRightToLeft
    }

    override var hash: Int { bars.count ^ backgrounds.count ^ Int(markerTrailingX) }

    /// Draws the decoration for a paragraph occupying `rect` (full width),
    /// whose first line occupies `firstLine` vertically.
    func draw(in context: CGContext, rect: CGRect, firstLineTop: CGFloat) {
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }

        // Lines of the same block overlap by one point so no seam shows between them.
        for background in backgrounds {
            let height = rect.height + (background.roundsBottom ? 0 : Self.overlap)
            let x = isRightToLeft ? rect.minX : rect.minX + background.x
            let area = CGRect(x: x, y: rect.minY, width: rect.width - background.x, height: height)
            var corners: UIRectCorner = []
            if background.roundsTop { corners.formUnion([.topLeft, .topRight]) }
            if background.roundsBottom { corners.formUnion([.bottomLeft, .bottomRight]) }
            background.color.setFill()
            UIBezierPath(
                roundedRect: area,
                byRoundingCorners: corners,
                cornerRadii: CGSize(width: background.cornerRadius, height: background.cornerRadius)
            ).fill()
        }
        for bar in bars {
            bar.color.setFill()
            let height = rect.height + (bar.continues ? Self.overlap : 0)
            let x = isRightToLeft ? rect.maxX - bar.x - bar.width : rect.minX + bar.x
            UIBezierPath(rect: CGRect(x: x, y: rect.minY, width: bar.width, height: height)).fill()
        }
        if let marker {
            let size = marker.size()
            let x = isRightToLeft ? rect.maxX - markerTrailingX : rect.minX + markerTrailingX - size.width
            marker.draw(at: CGPoint(x: x, y: rect.minY + firstLineTop))
        }
    }
}

/// A layout fragment that draws its paragraph's ``BlockDecoration`` behind the text.
final class ComposerLayoutFragment: NSTextLayoutFragment {
    var decoration: BlockDecoration?

    private var containerWidth: CGFloat {
        textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
    }

    override var renderingSurfaceBounds: CGRect {
        guard decoration != nil else { return super.renderingSurfaceBounds }
        let full = CGRect(x: -layoutFragmentFrame.minX, y: 0, width: containerWidth, height: layoutFragmentFrame.height + BlockDecoration.overlap)
        return super.renderingSurfaceBounds.union(full)
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        if let decoration {
            let rect = CGRect(x: point.x - layoutFragmentFrame.minX, y: point.y, width: containerWidth, height: layoutFragmentFrame.height)
            let firstLineTop = textLineFragments.first?.typographicBounds.minY ?? 0
            decoration.draw(in: context, rect: rect, firstLineTop: firstLineTop)
        }
        super.draw(at: point, in: context)
    }
}

/// Creates ``ComposerLayoutFragment``s for decorated paragraphs.
final class ComposerLayoutManagerDelegate: NSObject, NSTextLayoutManagerDelegate {
    func textLayoutManager(
        _ textLayoutManager: NSTextLayoutManager,
        textLayoutFragmentFor location: any NSTextLocation,
        in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
        guard let paragraph = textElement as? NSTextParagraph,
              paragraph.attributedString.length > 0,
              let decoration = paragraph.attributedString.attribute(.blockDecoration, at: 0, effectiveRange: nil) as? BlockDecoration
        else {
            return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange)
        }
        let fragment = ComposerLayoutFragment(textElement: textElement, range: textElement.elementRange)
        fragment.decoration = decoration
        return fragment
    }
}

/// Draws the decoration of an empty last paragraph, which TextKit lays out
/// without a text element (e.g. a new, empty list item).
final class TrailingDecorationView: UIView {
    var decoration: BlockDecoration? {
        didSet { setNeedsDisplay() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draw(_ rect: CGRect) {
        guard let decoration, let context = UIGraphicsGetCurrentContext() else { return }
        decoration.draw(in: context, rect: bounds, firstLineTop: 0)
    }
}
#endif
