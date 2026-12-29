import AppKit
import FmgrCore

extension MainWindowController {
    func wireStash() {
        let tray = dualPaneVC.stashTray
        tray.onAddURLs = { [weak self] urls in
            self?.addURLsToStash(urls, revealTray: true)
        }
        tray.onRemovePath = { [weak self] path in
            self?.runtimeState.stash.remove(path: path)
            self?.refreshStashUI()
        }
        tray.onCopyHere = { [weak self] in self?.copyStashHere() }
        tray.onMoveHere = { [weak self] in self?.moveStashHere() }
        tray.onZipHere = { [weak self] in self?.zipStashHere() }
        tray.onCopyPaths = { [weak self] in self?.copyStashPaths() }
        tray.onClear = { [weak self] in
            self?.runtimeState.stash.clear()
            self?.refreshStashUI()
            self?.dualPaneVC.activePaneVC.showTransientStatus("Cleared Stash")
        }
        tray.onClose = { [weak self] in
            self?.dualPaneVC.setStashVisible(false)
        }
        let addHandler: ([URL]) -> Void = { [weak self] urls in
            self?.addURLsToStash(urls, revealTray: true)
        }
        dualPaneVC.leftPaneVC.onAddToStash = addHandler
        dualPaneVC.rightPaneVC.onAddToStash = addHandler
        refreshStashUI()
    }

    @objc func toggleStashAction(_ sender: Any?) {
        dualPaneVC.setStashVisible(!dualPaneVC.isStashVisible)
        refreshStashUI()
    }

    @objc func addToStashAction(_ sender: Any?) {
        let urls = dualPaneVC.activePaneVC.selectedURLsOrCurrentDirectory()
        addURLsToStash(urls, revealTray: true)
    }

    func addURLsToStash(_ urls: [URL], revealTray: Bool = true) {
        guard !urls.isEmpty else { return }
        let added = runtimeState.stash.add(urls.map(\.path))
        if revealTray && !dualPaneVC.isStashVisible {
            dualPaneVC.setStashVisible(true)
        }
        refreshStashUI()
        let msg = added > 0
            ? "Stashed \(added) \(added == 1 ? "item" : "items")"
            : "Already in Stash"
        dualPaneVC.activePaneVC.showTransientStatus(msg)
    }

    func copyStashHere() {
        guard let destPath = session.activeTab()?.currentPath else { return }
        let destURL = URL(fileURLWithPath: destPath)
        let sources = runtimeState.stash.entries().filter(\.exists).map { URL(fileURLWithPath: $0.path) }
        guard !sources.isEmpty else { return }
        dualPaneVC.activePaneVC.showTransientStatus("Copying \(sources.count) from Stash…", autoClear: false)
        FileTransferCenter.shared.runUncancellable { () -> ([URL], Error?) in
            let engine = LocalFileSystemEngine()
            var copiedURLs: [URL] = []
            var firstError: Error?
            for url in sources {
                do { copiedURLs.append(try engine.copyItem(at: url, toDirectory: destURL)) }
                catch { if firstError == nil { firstError = error } }
            }
            return (copiedURLs, firstError)
        } onFinish: { [weak self] outcome in
            let (copiedURLs, firstError) = outcome
            guard let self else { return }
            if !copiedURLs.isEmpty { self.recordUndoAction(.create(kind: .copy, items: copiedURLs)) }
            self.dualPaneVC.reloadAllVisiblePanes()
            let copied = copiedURLs.count
            if let firstError {
                self.dualPaneVC.activePaneVC.showTransientStatus("Copied \(copied); error: \(firstError.localizedDescription)", duration: 3.5)
            } else {
                self.dualPaneVC.activePaneVC.showTransientStatus("Copied \(copied) \(copied == 1 ? "item" : "items") from Stash")
            }
        }
    }

    func moveStashHere() {
        guard let destPath = session.activeTab()?.currentPath else { return }
        let destURL = URL(fileURLWithPath: destPath)
        let sources = runtimeState.stash.entries().filter(\.exists).map { URL(fileURLWithPath: $0.path) }
        guard !sources.isEmpty else { return }
        dualPaneVC.activePaneVC.showTransientStatus("Moving \(sources.count) from Stash…", autoClear: false)
        FileTransferCenter.shared.runUncancellable { () -> ([String], [FileMoveRecord], Error?) in
            let engine = LocalFileSystemEngine()
            var movedPaths: [String] = []
            var moveRecords: [FileMoveRecord] = []
            var firstError: Error?
            for url in sources {
                do {
                    let dest = try engine.moveItem(at: url, toDirectory: destURL)
                    movedPaths.append(url.path)
                    if DirectoryHistory.normalize(url.path) != DirectoryHistory.normalize(dest.path) {
                        moveRecords.append(FileMoveRecord(from: url, to: dest))
                    }
                }
                catch { if firstError == nil { firstError = error } }
            }
            return (movedPaths, moveRecords, firstError)
        } onFinish: { [weak self] outcome in
            let (movedPaths, moveRecords, firstError) = outcome
            guard let self else { return }
            if !moveRecords.isEmpty { self.recordUndoAction(.move(items: moveRecords)) }
            self.runtimeState.stash.remove(movedPaths)
            self.refreshStashUI()
            self.dualPaneVC.reloadAllVisiblePanes()
            let count = movedPaths.count
            if let firstError {
                self.dualPaneVC.activePaneVC.showTransientStatus("Moved \(count); error: \(firstError.localizedDescription)", duration: 3.5)
            } else {
                self.dualPaneVC.activePaneVC.showTransientStatus("Moved \(count) \(count == 1 ? "item" : "items") from Stash")
            }
        }
    }

    func zipStashHere() {
        guard let destPath = session.activeTab()?.currentPath else { return }
        let destDir = URL(fileURLWithPath: destPath)
        let archiveURL = StashState.archiveURL(in: destDir)
        let sourcePaths = runtimeState.stash.paths
        guard !sourcePaths.isEmpty else { return }
        dualPaneVC.activePaneVC.showTransientStatus("Creating \(archiveURL.lastPathComponent)…", autoClear: false)
        FileTransferCenter.shared.runUncancellable { () -> Result<URL, Error> in
            Result {
                try StashState.createZip(from: sourcePaths, to: archiveURL)
                return archiveURL
            }
        } onFinish: { [weak self] result in
            guard let self else { return }
            switch result {
            case let .success(url):
                self.recordUndoAction(.create(kind: .createZip, items: [url]))
                if DirectoryHistory.normalize(destDir.path) == self.session.activeTab()?.currentPath {
                    self.session.setSelectedPath(url.path, in: self.session.activePaneSide)
                }
                self.dualPaneVC.reloadAllVisiblePanes()
                self.dualPaneVC.activePaneVC.showTransientStatus("Created \(url.lastPathComponent)")
            case let .failure(error):
                FileActionPrompts.showError(title: "Zip Failed", message: error.localizedDescription)
            }
        }
    }

    func copyStashPaths() {
        let urls = runtimeState.stash.paths.map { URL(fileURLWithPath: $0) }
        guard !urls.isEmpty else { return }
        let text = PathCopyFormatter.agentPathsText(for: urls)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        dualPaneVC.activePaneVC.showTransientStatus("Copied \(urls.count) \(urls.count == 1 ? "path" : "paths") (NFC)")
    }

    private func refreshStashUI() {
        dualPaneVC.stashTray.update(entries: runtimeState.stash.entries())
    }
}
