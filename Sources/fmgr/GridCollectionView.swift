import AppKit
import FmgrCore

@MainActor
final class GridCollectionView: NSCollectionView {
    var onActivatePane: (() -> Void)?
    var onKeyAction: ((NSEvent) -> Bool)?
    var menuProvider: ((NSEvent) -> NSMenu?)?
    var onMarqueeSelection: (() -> Void)?
    private var contentGeneration = 0

    override func reloadData() {
        contentGeneration += 1
        super.reloadData()
    }

    override func mouseDown(with event: NSEvent) {
        onActivatePane?()
        if trackMarquee(with: event) { return }
        super.mouseDown(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if onKeyAction?(event) == true { return }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onActivatePane?()
        return menuProvider?(event)
    }

    /// Dragging a thumbnail, a name, or any part of a selected card moves files; everything else draws a selection box.
    private func canStartMarquee(at point: NSPoint) -> Bool {
        guard let indexPath = indexPathForItem(at: point) else { return true }
        if selectionIndexPaths.contains(indexPath) { return false }
        guard let item = item(at: indexPath) as? GridItemView else { return false }
        return !item.thumbView.convert(item.thumbView.bounds, to: self).contains(point)
            && !item.nameLabel.drawnTextRect(in: self).contains(point)
    }

    private func trackMarquee(with event: NSEvent) -> Bool {
        guard let window, event.clickCount <= 1, !event.modifierFlags.contains(.control),
              canStartMarquee(at: convert(event.locationInWindow, from: nil)),
              MarqueeSelectionTracker.pressBecomesDrag(event, in: window) else { return false }
        window.makeFirstResponder(self)
        let generation = contentGeneration
        MarqueeSelectionTracker(
            view: self,
            initialSelection: IndexSet(selectionIndexPaths.map(\.item)),
            hits: { [unowned self] rect in
                let attributes = collectionViewLayout?.layoutAttributesForElements(in: rect) ?? []
                let frames = attributes.lazy
                    .filter { $0.representedElementCategory == .item }
                    .compactMap { attribute in attribute.indexPath.map { (index: $0.item, frame: attribute.frame) } }
                return MarqueeSelectionCalculator.hits(in: rect, candidates: frames)
            },
            apply: { [unowned self] indexes in
                selectionIndexPaths = Set(indexes.map { IndexPath(item: $0, section: 0) })
                onMarqueeSelection?()
            },
            isCurrent: { [unowned self] in contentGeneration == generation }
        ).run(from: event, in: window)
        return true
    }
}
