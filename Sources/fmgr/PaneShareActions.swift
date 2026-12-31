import AppKit
import FmgrCore

@MainActor
enum ShareMenuBuilder {
    /// macOS's own `Share…` item; it keeps its picker alive and needs no submenu or delegate.
    static func contextItem(for urls: [URL]) -> NSMenuItem? {
        urls.isEmpty ? nil : NSSharingServicePicker(items: urls).standardShareMenuItem
    }
}

extension MainWindowController {
    /// The menu bar item is built once, so it creates the picker for the current selection when chosen.
    @objc func shareAction(_ sender: Any?) {
        guard canActOnSelection() else { return }
        let pane = dualPaneVC.activePaneVC
        let picker = NSSharingServicePicker(items: pane.selectedEntries().map(\.url))
        runtimeState.sharingPicker = picker
        let anchor = pane.shareAnchor()
        picker.show(relativeTo: anchor.rect, of: anchor.view, preferredEdge: .maxY)
    }

    @objc func toggleSyncNavigationAction(_ sender: Any?) {
        guard session.activeWorkspace.splitEnabled else { return }
        session.toggleSyncNavigation()
        dualPaneVC.activePaneVC.showTransientStatus(session.isSyncNavigationEnabled ? "Sync Navigation on" : "Sync Navigation off")
    }

    func validateSyncNavigationItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.state = session.isSyncNavigationEnabled ? .on : .off
        return session.activeWorkspace.splitEnabled
    }
}

extension PaneViewController {
    /// The first selected row or grid item when it is on screen, otherwise the whole pane.
    func shareAnchor() -> (view: NSView, rect: NSRect) {
        guard let focused = view.window?.firstResponder as? NSView, focused.isDescendant(of: view) else { return (view, view.bounds) }
        var rect = NSRect.zero
        if let table = focused as? NSTableView, let row = table.selectedRowIndexes.first {
            rect = table.rect(ofRow: row)
        } else if let grid = focused as? NSCollectionView, let path = grid.selectionIndexPaths.min(),
                  let frame = grid.layoutAttributesForItem(at: path)?.frame {
            rect = frame
        }
        rect = rect.intersection(focused.visibleRect)
        return rect.isEmpty ? (view, view.bounds) : (focused, rect)
    }
}
