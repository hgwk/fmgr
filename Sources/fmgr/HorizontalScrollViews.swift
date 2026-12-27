import AppKit

/// Horizontal-capable `NSScrollView` that also converts Shift+vertical wheel events into horizontal scroll.
@MainActor
final class HorizontalWheelScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        let isShiftWheel = event.modifierFlags.contains(.shift)
            && abs(event.scrollingDeltaY) > 0
            && event.scrollingDeltaX == 0
        if isShiftWheel {
            Self.scrollHorizontally(self, delta: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas)
            return
        }
        super.scrollWheel(with: event)
    }

    static func scrollHorizontally(_ scrollView: NSScrollView, delta: CGFloat, precise: Bool) {
        let step = precise ? delta : delta * 10
        let clip = scrollView.contentView
        let maxX = max(0, clip.documentRect.width - clip.bounds.width)
        guard maxX > 0 else { return }
        let nextX = min(max(0, clip.bounds.origin.x - step), maxX)
        guard abs(nextX - clip.bounds.origin.x) > 0.01 else { return }
        clip.scroll(to: NSPoint(x: nextX, y: clip.bounds.origin.y))
        scrollView.reflectScrolledClipView(clip)
    }
}

/// Nested vertical `NSScrollView` inside a column that forwards horizontal swipes and Shift+wheel
/// events to the enclosing horizontal column strip instead of swallowing them.
@MainActor
final class ColumnInnerScrollView: NSScrollView {
    private enum ScrollAxis { case none, horizontal, vertical }
    private var gestureAxis: ScrollAxis = .none

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        horizontalScrollElasticity = .none
        usesPredominantAxisScrolling = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func scrollWheel(with event: NSEvent) {
        let isShiftWheel = event.modifierFlags.contains(.shift)
            && abs(event.scrollingDeltaY) > 0
            && event.scrollingDeltaX == 0
        if isShiftWheel, let outer = enclosingScrollView {
            HorizontalWheelScrollView.scrollHorizontally(
                outer,
                delta: event.scrollingDeltaY,
                precise: event.hasPreciseScrollingDeltas
            )
            return
        }

        let phase = event.phase
        let momentum = event.momentumPhase
        let dx = abs(event.scrollingDeltaX)
        let dy = abs(event.scrollingDeltaY)

        // Discrete wheel event (no trackpad gesture phase).
        if phase.isEmpty && momentum.isEmpty {
            if dx > dy, let outer = enclosingScrollView {
                outer.scrollWheel(with: event)
                return
            }
            super.scrollWheel(with: event)
            return
        }

        if phase == .began {
            gestureAxis = .none
        }
        if gestureAxis == .none && (dx > 0 || dy > 0) {
            gestureAxis = dx > dy ? .horizontal : .vertical
        }

        let shouldReset = momentum == .ended || momentum == .cancelled
            || (momentum.isEmpty && (phase == .ended || phase == .cancelled))

        if gestureAxis == .horizontal, let outer = enclosingScrollView {
            outer.scrollWheel(with: event)
            if shouldReset { gestureAxis = .none }
            return
        }
        if shouldReset { gestureAxis = .none }
        super.scrollWheel(with: event)
    }
}
