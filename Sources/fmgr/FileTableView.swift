import AppKit
import FmgrCore

@MainActor
final class FileTableView: NSTableView {
    var onActivatePane: (() -> Void)?
    var onKeyAction: ((NSEvent) -> Bool)?
    var onEmptyAreaClick: (() -> Void)?
    var menuProvider: ((NSEvent) -> NSMenu?)?
    var onMarqueeBegan: (() -> Void)?
    /// `completed` is false when a reload cut the drag short.
    var onMarqueeEnded: ((_ completed: Bool) -> Void)?
    private var contentGeneration = 0

    override func reloadData() {
        contentGeneration += 1
        super.reloadData()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?(event) ?? super.menu(for: event)
    }

    override func mouseDown(with event: NSEvent) {
        onActivatePane?()
        if trackMarquee(with: event) { return }
        let clickedRow = row(at: convert(event.locationInWindow, from: nil))
        let mods = event.modifierFlags.intersection([.shift, .command])
        super.mouseDown(with: event)
        if clickedRow < 0 && mods.isEmpty {
            deselectAll(nil)
            onEmptyAreaClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onActivatePane?()
        super.rightMouseDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onActivatePane?() }
        return accepted
    }

    override func keyDown(with event: NSEvent) {
        if onKeyAction?(event) == true { return }
        super.keyDown(with: event)
    }

    /// Dragging an icon, a name, or any part of a selected row moves files. Empty space, group headers,
    /// and the blank rest of an unselected row draw a selection box, so a full folder still has room to start one.
    private func canStartMarquee(at point: NSPoint) -> Bool {
        let row = row(at: point)
        guard row >= 0, isSelectable(row) else { return true }
        guard !selectedRowIndexes.contains(row) else { return false }
        guard let cell = view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView else { return false }
        let content = [cell.imageView.map { convert($0.bounds, from: $0) }, cell.textField?.drawnTextRect(in: self)].compactMap { $0 }
        guard let first = content.first else { return false }
        return !content.dropFirst().reduce(first) { $0.union($1) }.contains(point)
    }

    private func isSelectable(_ row: Int) -> Bool {
        delegate?.tableView?(self, shouldSelectRow: row) ?? true
    }

    private func trackMarquee(with event: NSEvent) -> Bool {
        guard let window, event.clickCount <= 1, !event.modifierFlags.contains(.control),
              canStartMarquee(at: convert(event.locationInWindow, from: nil)),
              MarqueeSelectionTracker.pressBecomesDrag(event, in: window) else { return false }
        if window.firstResponder !== self { window.makeFirstResponder(self) }
        let generation = contentGeneration
        onMarqueeBegan?()
        let completed = MarqueeSelectionTracker(
            view: self,
            initialSelection: selectedRowIndexes,
            hits: { [unowned self] rect in
                let span = NSRect(x: bounds.minX, y: rect.minY, width: bounds.width, height: rect.height)
                let rows = Range(rows(in: span)) ?? 0..<0
                return MarqueeSelectionCalculator.hits(
                    in: span, candidates: rows.lazy.map { (index: $0, frame: self.rect(ofRow: $0)) }, isSelectable: isSelectable
                )
            },
            apply: { [unowned self] in selectRowIndexes($0, byExtendingSelection: false) },
            isCurrent: { [unowned self] in contentGeneration == generation }
        ).run(from: event, in: window)
        onMarqueeEnded?(completed)
        return true
    }
}
