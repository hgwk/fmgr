import AppKit
import FmgrCore

/// Runs one drag-to-select gesture over the flipped document view of a scroll view.
@MainActor
struct MarqueeSelectionTracker {
    let view: NSView
    let initialSelection: IndexSet
    /// Items under a rect in the view's coordinates.
    let hits: (NSRect) -> IndexSet
    /// Called only when the selected set changes.
    let apply: (IndexSet) -> Void
    /// Turns false when the content reloads, because the item indexes no longer match.
    let isCurrent: () -> Bool

    private static let tick: TimeInterval = 1.0 / 60

    /// Waits until a press turns into a drag or a click. A click's mouse-up goes back to the queue,
    /// so the caller can hand the original event to AppKit's normal click handling.
    static func pressBecomesDrag(_ event: NSEvent, in window: NSWindow) -> Bool {
        while let next = window.nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true
        ) {
            if next.type == .leftMouseUp {
                window.postEvent(next, atStart: true)
                return false
            }
            if MarqueeSelectionCalculator.exceedsThreshold(from: event.locationInWindow, to: next.locationInWindow) { return true }
        }
        return false
    }

    /// Tracks until mouse-up. Returns false if the content was reloaded or removed on the way.
    @discardableResult
    func run(from event: NSEvent, in window: NSWindow) -> Bool {
        guard let scrollView = view.enclosingScrollView else { return false }
        let start = view.convert(event.locationInWindow, from: nil)
        let isToggling = !event.modifierFlags.isDisjoint(with: [.command, .shift])
        let overlay = MarqueeSelectionOverlay(frame: scrollView.convert(viewport(of: scrollView), from: view))
        scrollView.addSubview(overlay, positioned: .above, relativeTo: scrollView.contentView)
        defer { overlay.removeFromSuperview() }

        var pointer = window.mouseLocationOutsideOfEventStream
        if let current = NSApp.currentEvent, current.type == .leftMouseDragged { pointer = current.locationInWindow }
        var selection = initialSelection
        var lastScroll = Date.distantPast
        while true {
            guard view.window === window, isCurrent() else {
                overlay.isHidden = true
                discardUntilMouseUp(in: window)
                return false
            }
            var isScrolling = false
            if Date().timeIntervalSince(lastScroll) >= Self.tick {
                isScrolling = autoscroll(scrollView, pointer: pointer, start: start)
                if isScrolling { lastScroll = Date() }
            } else {
                isScrolling = true
            }

            let rect = MarqueeSelectionCalculator.rect(from: start, to: view.convert(pointer, from: nil))
            overlay.show(overlay.convert(rect, from: view))
            let next = MarqueeSelectionCalculator.selection(initial: initialSelection, hits: hits(rect), isToggling: isToggling)
            if next != selection {
                selection = next
                apply(next)
            }

            let deadline = isScrolling ? Date(timeIntervalSinceNow: Self.tick) : .distantFuture
            guard let event = window.nextEvent(
                matching: [.leftMouseDragged, .leftMouseUp], until: deadline, inMode: .eventTracking, dequeue: true
            ) else { continue }
            if event.type == .leftMouseUp { return view.window === window && isCurrent() }
            pointer = event.locationInWindow
        }
    }

    /// Visible part of the document in its own coordinates, without the area under a table header.
    private func viewport(of scrollView: NSScrollView) -> NSRect {
        let clip = scrollView.contentView
        var rect = clip.bounds
        rect.origin.y += clip.contentInsets.top
        rect.size.height = max(0, rect.height - clip.contentInsets.top)
        return view.convert(rect, from: clip)
    }

    private func autoscroll(_ scrollView: NSScrollView, pointer: NSPoint, start: NSPoint) -> Bool {
        let visible = viewport(of: scrollView)
        let step = MarqueeSelectionCalculator.autoscrollStep(
            pointerY: view.convert(pointer, from: nil).y, startY: start.y, viewport: visible.minY...visible.maxY
        )
        guard step != 0 else { return false }
        let clip = scrollView.contentView
        let target = clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: step)).origin
        guard abs(target.y - clip.bounds.origin.y) > 0.1 else { return false }
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: target.y))
        scrollView.reflectScrolledClipView(clip)
        return true
    }

    private func discardUntilMouseUp(in window: NSWindow) {
        while let event = window.nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture, inMode: .eventTracking, dequeue: true
        ), event.type != .leftMouseUp {}
    }
}

extension NSTextField {
    /// Where the text is drawn, with a small margin. A label's frame is usually wider than its text.
    func drawnTextRect(in view: NSView) -> NSRect {
        let width = min(bounds.width, cell?.cellSize(forBounds: bounds).width ?? bounds.width)
        let x = alignment == .center ? (bounds.width - width) / 2 : (alignment == .right ? bounds.width - width : 0)
        return view.convert(NSRect(x: x, y: 0, width: width, height: bounds.height).insetBy(dx: -3, dy: -3), from: self)
    }
}
