import AppKit

/// Split view that reports a double-click on a vertical divider instead of starting another drag.
@MainActor
class ResettableSplitView: NSSplitView {
    /// Receives the divider index, which counts collapsed panes too, as `setPosition(_:ofDividerAt:)` does.
    var onDoubleClickDivider: ((Int) -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let onDoubleClickDivider,
           let index = dividerIndex(at: convert(event.locationInWindow, from: nil)) {
            onDoubleClickDivider(index)
            return
        }
        super.mouseDown(with: event)
    }

    /// Hits a band at least 8pt wide centered on the divider. A divider beside a collapsed pane never matches.
    func dividerIndex(at point: NSPoint) -> Int? {
        guard isVertical else { return nil }
        let panes = arrangedSubviews
        let halfBand = max(dividerThickness, 8) / 2
        return panes.indices.dropLast().first { index in
            let left = panes[index], right = panes[index + 1]
            guard !isCollapsed(left), !isCollapsed(right) else { return false }
            let center = (left.frame.maxX + right.frame.minX) / 2
            return abs(point.x - center) <= halfBand
        }
    }

    private func isCollapsed(_ pane: NSView) -> Bool {
        pane.isHidden || isSubviewCollapsed(pane)
    }
}
