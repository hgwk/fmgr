import Foundation

/// Pure geometry and selection rules for drag-to-select. Coordinates are flipped: `y` grows downwards.
public enum MarqueeSelectionCalculator {
    public static let dragThreshold: CGFloat = 4

    /// Rect between two corners in any drag direction, at least 1pt on each side so a straight drag still hits items.
    public static func rect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: max(1, abs(end.x - start.x)),
            height: max(1, abs(end.y - start.y))
        )
    }

    public static func exceedsThreshold(from start: CGPoint, to end: CGPoint) -> Bool {
        hypot(end.x - start.x, end.y - start.y) >= dragThreshold
    }

    /// Indexes whose frame overlaps `rect`, without rows that cannot be selected such as date group headers.
    public static func hits(
        in rect: CGRect,
        candidates: some Sequence<(index: Int, frame: CGRect)>,
        isSelectable: (Int) -> Bool = { _ in true }
    ) -> IndexSet {
        var result = IndexSet()
        for (index, frame) in candidates where frame.intersects(rect) && isSelectable(index) {
            result.insert(index)
        }
        return result
    }

    /// Replaces the selection, or with ⌘ / ⇧ flips the hit items against the selection from before the drag.
    public static func selection(initial: IndexSet, hits: IndexSet, isToggling: Bool) -> IndexSet {
        isToggling ? initial.symmetricDifference(hits) : hits
    }

    /// Vertical scroll distance for one tick while the pointer is near or past a viewport edge; 0 means no scrolling.
    /// Scrolls only in the direction of the drag, so starting next to an edge does not move the content.
    public static func autoscrollStep(
        pointerY: CGFloat,
        startY: CGFloat,
        viewport: ClosedRange<CGFloat>,
        edge: CGFloat = 20,
        maxStep: CGFloat = 24
    ) -> CGFloat {
        let zone = min(edge, (viewport.upperBound - viewport.lowerBound) / 4)
        guard zone > 0 else { return 0 }
        let below = pointerY - (viewport.upperBound - zone)
        let above = (viewport.lowerBound + zone) - pointerY
        if below > 0, pointerY > startY { return min(maxStep, max(1, below / zone * 6)) }
        if above > 0, pointerY < startY { return -min(maxStep, max(1, above / zone * 6)) }
        return 0
    }
}
