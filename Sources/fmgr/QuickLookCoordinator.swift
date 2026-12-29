import AppKit
@preconcurrency import Quartz

@MainActor
final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private var previewURLs: [URL] = []
    var onMoveSelection: ((Int) -> Void)?

    var isVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    func toggle(urls: [URL]) {
        guard let panel = QLPreviewPanel.shared() else { return }
        if isVisible {
            panel.orderOut(nil)
            return
        }
        guard !urls.isEmpty else { return }
        previewURLs = urls
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        // Keep the main window key so List/Column/Grid arrow keys and Space toggle keep working (Finder-style).
        panel.orderFront(nil)
    }

    func close() {
        guard isVisible else { return }
        QLPreviewPanel.shared().orderOut(nil)
    }

    func update(urls: [URL]) {
        guard isVisible, let panel = QLPreviewPanel.shared() else { return }
        previewURLs = urls
        panel.reloadData()
        if urls.count == 1 {
            panel.currentPreviewItemIndex = 0
        }
    }

    func attach(panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    func detach(panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    /// Clears the shared panel's unretained references before this coordinator's window is released.
    func detachIfOwned() {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared() else { return }
        let ownsDataSource = (panel.dataSource as AnyObject?) === self
        let ownsDelegate = (panel.delegate as AnyObject?) === self
        guard ownsDataSource || ownsDelegate else { return }
        detach(panel: panel)
        panel.orderOut(nil)
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { previewURLs.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated {
            guard previewURLs.indices.contains(index) else { return nil }
            return previewURLs[index] as NSURL
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard modifiers.isEmpty else { return false }
        let keyCode = event.keyCode
        return MainActor.assumeIsolated {
            switch keyCode {
            case 126: // Up Arrow
                onMoveSelection?(-1)
                return true
            case 125: // Down Arrow
                onMoveSelection?(1)
                return true
            case 123 where previewURLs.count <= 1: // Left Arrow
                onMoveSelection?(-1)
                return true
            case 124 where previewURLs.count <= 1: // Right Arrow
                onMoveSelection?(1)
                return true
            default:
                return false
            }
        }
    }
}
