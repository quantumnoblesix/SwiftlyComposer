#if canImport(UIKit)
import SwiftUI

/// The small capsule at the top of the field: drag it up to expand the field and
/// down to collapse it. VoiceOver gets a button instead.
struct ComposerExpandHandle: View {
    @Binding private var isExpanded: Bool
    /// The vertical translation while dragging (negative is up), otherwise 0.
    @Binding private var drag: CGFloat
    private let color: Color
    private let expandLabel: String
    private let collapseLabel: String

    /// Resets by itself when the gesture ends, also when the system cancels it.
    @GestureState private var isDragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far to drag before the field expands or collapses.
    static let threshold: CGFloat = 40

    init(isExpanded: Binding<Bool>, drag: Binding<CGFloat>, color: Color, expandLabel: String, collapseLabel: String) {
        _isExpanded = isExpanded
        _drag = drag
        self.color = color
        self.expandLabel = expandLabel
        self.collapseLabel = collapseLabel
    }

    /// Whether the field is expanded after dragging the handle by `translation` and letting go.
    static func isExpanded(after translation: CGFloat, from isExpanded: Bool) -> Bool {
        isExpanded ? translation < threshold : translation <= -threshold
    }

    var body: some View {
        Capsule()
            .fill(color)
            .frame(width: 36, height: 5)
            .frame(maxWidth: .infinity, minHeight: 20)
            .contentShape(TouchArea())
            .gesture(dragGesture)
            .onChange(of: isDragging) { _, isDragging in
                // A cancelled gesture doesn't call `onEnded`.
                if !isDragging { settle(isExpanded) }
            }
            .onDisappear { drag = 0 }
            .accessibilityElement()
            .accessibilityLabel(isExpanded ? collapseLabel : expandLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { settle(!isExpanded) }
    }

    /// The handle's frame and the gap above the field, for a touch area 28 pt high. The text
    /// begins right below, and its first line has to stay selectable.
    struct TouchArea: Shape {
        static let reach: CGFloat = 8

        func path(in rect: CGRect) -> Path {
            Path(CGRect(x: rect.minX, y: rect.minY - Self.reach, width: rect.width, height: rect.height + Self.reach))
        }
    }

    private var dragGesture: some Gesture {
        // The handle moves with the field, so its own coordinates would move under the finger.
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { drag = $0.translation.height }
            .onEnded { settle(Self.isExpanded(after: $0.translation.height, from: isExpanded)) }
    }

    /// Ends a drag or a VoiceOver activation.
    private func settle(_ expanded: Bool) {
        guard drag != 0 || expanded != isExpanded else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) {
            drag = 0
            isExpanded = expanded
        }
    }
}
#endif
