import AppKit
import FmgrCore

extension PaneViewController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(NSText.copy(_:)):
            return !selectedEntries().isEmpty
        case #selector(NSText.paste(_:)), #selector(moveItemHere(_:)):
            return ClipboardFileTransfer.hasFileURLs()
        case #selector(NSText.selectAll(_:)):
            let count = session.activeTab(in: side)?.viewMode == .column ? columnVC.activeColumnCount : displayedEntries.count
            return count > 0
        case #selector(deselectAll(_:)):
            return !selectedEntries().isEmpty
        case #selector(invertSelection(_:)), #selector(selectByPattern(_:)):
            if view.window?.firstResponder is NSText { return false }
            let count = session.activeTab(in: side)?.viewMode == .column ? columnVC.activeColumnCount : displayedEntries.count
            return count > 0
        case #selector(NSText.cut(_:)):
            return false
        default:
            return true
        }
    }

    @objc func copy(_ sender: Any?) {
        copySelectedFiles()
    }

    @objc func paste(_ sender: Any?) {
        pasteFilesFromClipboard(move: false)
    }

    @objc func moveItemHere(_ sender: Any?) {
        pasteFilesFromClipboard(move: true)
    }

    func copySelectedFiles(_ explicit: [FileEntry]? = nil) {
        let targets = explicit ?? selectedEntries()
        let urls = targets.map(\.url)
        guard !urls.isEmpty else { return }
        ClipboardFileTransfer.writeFileURLs(urls)
        let noun = urls.count == 1 ? "item" : "items"
        showTransientStatus("Copied \(urls.count) \(noun) to clipboard")
    }

    func copyAgentPaths(_ explicit: [FileEntry]? = nil) {
        let targets = explicit ?? selectedEntries()
        let urls = !targets.isEmpty ? targets.map(\.url) : (session.activeTab(in: side).map { [URL(fileURLWithPath: $0.currentPath)] } ?? [])
        guard !urls.isEmpty else { return }
        let formatted = PathCopyFormatter.agentPathsText(for: urls)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(formatted, forType: .string)
        let noun = urls.count == 1 ? "path" : "paths"
        showTransientStatus("Copied \(urls.count) \(noun) (NFC)")
    }

    func copyRelativePaths(_ explicit: [FileEntry]? = nil) {
        let targets = explicit ?? selectedEntries()
        let paths = targets.map(\.path)
        guard !paths.isEmpty else { return }
        let otherPanePath = session.activeWorkspace.splitEnabled ? session.activeTab(in: side.other)?.currentPath : nil
        let result = RelativePathFormatter.formatSelection(
            paths: paths,
            bookmarks: session.activeWorkspace.pinnedFolders,
            otherPanePath: otherPanePath,
            currentFolder: session.activeTab(in: side)?.currentPath
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result.text, forType: .string)
        if let label = result.baseLabel {
            showTransientStatus(paths.count == 1 ? "Copied relative path (\(label))" : "Copied \(paths.count) relative paths (\(label))")
        } else {
            showTransientStatus(paths.count == 1 ? "Copied path (no shared root)" : "Copied \(paths.count) paths (no shared root)")
        }
    }

    func copyFilenames(_ explicit: [FileEntry]? = nil) {
        let names = (explicit ?? selectedEntries()).map { $0.url.lastPathComponent.precomposedStringWithCanonicalMapping }
        guard !names.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(names.joined(separator: "\n"), forType: .string)
        showTransientStatus(names.count == 1 ? "Copied filename" : "Copied \(names.count) filenames")
    }

    func pasteFilesFromClipboard(move: Bool) {
        let sources = ClipboardFileTransfer.readFileURLs()
        guard !sources.isEmpty, let destPath = session.activeTab(in: side)?.currentPath else { return }
        let destURL = URL(fileURLWithPath: destPath)
        FileTransferCenter.shared.start(
            move ? .move(to: destURL) : .copy(to: destURL),
            sources: sources,
            onRecordUndo: { [weak self] action in self?.onRecordUndo?(action) },
            onProgress: { [weak self] message in self?.showTransientStatus(message, autoClear: false) },
            onFinish: { [weak self] result in
                guard let self else { result.presentFailure(); return }
                if let first = result.outcome.urls.first,
                   self.session.activeTab(in: self.side)?.currentPath == destPath {
                    self.session.setSelectedPath(first.path, in: self.side)
                }
                self.reloadCurrentDirectory(force: true)
                self.showTransferResult(result)
            }
        )
    }

    func showTransientStatus(_ message: String, autoClear: Bool = true, duration: TimeInterval = 2.5) {
        transientStatusWork?.cancel()
        statusLabel.stringValue = message
        statusLabel.textColor = FmgrTheme.accentText
        guard autoClear else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.updateStatusBar(entries: self.displayedEntries, selected: self.selectedEntries())
            }
        }
        transientStatusWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
