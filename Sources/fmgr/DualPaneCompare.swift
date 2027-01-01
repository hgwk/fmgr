import AppKit
import FmgrCore

/// Directories the current compare badges were computed from.
struct ComparePathSnapshot: Equatable {
    let leftPath: String
    let rightPath: String
}

/// Identifies the pane load that last finished successfully.
struct PaneLoadStamp: Equatable {
    let path: String?
    let viewMode: ViewMode?
    let generation: Int

    @MainActor
    init(pane: PaneViewController) {
        path = pane.lastLoadedPath
        viewMode = pane.lastLoadedViewMode
        generation = pane.loadGeneration
    }
}

extension MainWindowController {
    func wireCompare() {
        for pane in [dualPaneVC.leftPaneVC, dualPaneVC.rightPaneVC] {
            let forward = pane.onEntriesLoaded
            pane.onEntriesLoaded = { [weak self, weak pane] in
                if let self, let pane {
                    self.runtimeState.compareLoadedPanes[pane.side] = PaneLoadStamp(pane: pane)
                }
                forward?()
            }
        }
        dualPaneVC.onPaneEntriesLoaded = { [weak self] in
            self?.refreshCompareIfActive()
        }
    }

    @objc func toggleCompareModeAction(_ sender: Any?) {
        if runtimeState.isCompareEnabled {
            runtimeState.isCompareEnabled = false
            runtimeState.compareDifferencesOnly = false
            runtimeState.compareRecursive = false
            runtimeState.compareGeneration += 1
            runtimeState.compareSnapshot = nil
            runtimeState.leftDiffBadges = [:]
            runtimeState.rightDiffBadges = [:]
            runtimeState.lastDiffSummary = nil
            runtimeState.lastRecursiveDiffSummary = nil
            applyCompareStateToPanes()
            dualPaneVC.activePaneVC.showTransientStatus("Compare mode off")
        } else {
            enableCompareMode()
        }
    }

    @objc func toggleDifferencesOnlyAction(_ sender: Any?) {
        if !runtimeState.isCompareEnabled {
            runtimeState.compareDifferencesOnly = true
            enableCompareMode()
            return
        }
        runtimeState.compareDifferencesOnly.toggle()
        applyCompareStateToPanes()
        let msg = runtimeState.compareDifferencesOnly ? "Showing differences only" : "Showing all items"
        dualPaneVC.activePaneVC.showTransientStatus(msg)
    }

    @objc func toggleRecursiveCompareAction(_ sender: Any?) {
        if !runtimeState.isCompareEnabled {
            runtimeState.compareRecursive = true
            enableCompareMode()
            return
        }
        runtimeState.compareRecursive.toggle()
        refreshCompareIfActive()
    }

    func enableCompareMode() {
        runtimeState.isCompareEnabled = true
        if !session.activeWorkspace.splitEnabled {
            session.setSplitEnabled(true)
        }
        refreshCompareIfActive()
    }

    func refreshCompareIfActive() {
        guard runtimeState.isCompareEnabled else { return }
        let paths = [PaneSide.left, .right].compactMap { session.activeTab(in: $0)?.currentPath }
        // A recursive scan can take seconds, so let it finish and scan once more instead of starting a second one.
        let scan = runtimeState.compareRecursive ? runtimeState.recursiveCompareFlight.beginIfIdle() : nil
        if runtimeState.compareRecursive, scan == nil, runtimeState.recursiveComparePaths == paths { return }
        runtimeState.compareGeneration += 1
        let gen = runtimeState.compareGeneration
        runtimeState.compareSnapshot = nil
        let snapshot = settledPanePaths()

        if runtimeState.compareRecursive {
            runtimeState.recursiveComparePaths = paths
            guard let scan else { return }
            guard paths.count == 2 else { _ = runtimeState.recursiveCompareFlight.finish(scan); return }
            let leftURL = URL(fileURLWithPath: paths[0])
            let rightURL = URL(fileURLWithPath: paths[1])
            Task { @MainActor [weak self] in
                let outcome = await Task.detached(priority: .userInitiated) {
                    DirectoryDiffRecursive.compare(leftRoot: leftURL, rightRoot: rightURL)
                }.value
                guard let self else { return }
                let needsAnotherScan = self.runtimeState.recursiveCompareFlight.finish(scan)
                defer { if needsAnotherScan { self.refreshCompareIfActive() } }
                guard self.runtimeState.isCompareEnabled, self.runtimeState.compareRecursive,
                      self.runtimeState.compareGeneration == gen else { return }
                self.runtimeState.leftDiffBadges = outcome.leftTopLevelBadges
                self.runtimeState.rightDiffBadges = outcome.rightTopLevelBadges
                self.runtimeState.lastDiffSummary = nil
                self.runtimeState.lastRecursiveDiffSummary = outcome.summary
                self.runtimeState.compareSnapshot = snapshot
                self.applyCompareStateToPanes()
                self.dualPaneVC.activePaneVC.showTransientStatus("Diff (recursive): \(outcome.summary.compactText)", duration: 3.5)
            }
            return
        }

        let leftEntries = currentEntries(for: dualPaneVC.leftPaneVC)
        let rightEntries = currentEntries(for: dualPaneVC.rightPaneVC)
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) {
                DirectoryDiff.compare(left: leftEntries, right: rightEntries)
            }.value
            guard let self, self.runtimeState.isCompareEnabled, !self.runtimeState.compareRecursive,
                  self.runtimeState.compareGeneration == gen else { return }
            self.runtimeState.leftDiffBadges = outcome.leftBadges
            self.runtimeState.rightDiffBadges = outcome.rightBadges
            self.runtimeState.lastDiffSummary = outcome.summary
            self.runtimeState.lastRecursiveDiffSummary = nil
            self.runtimeState.compareSnapshot = snapshot
            self.applyCompareStateToPanes()
            self.dualPaneVC.activePaneVC.showTransientStatus("Diff: \(outcome.summary.compactText)", duration: 3.5)
        }
    }

    /// Current left/right paths, or nil while either pane is loading or failed to load.
    private func settledPanePaths() -> ComparePathSnapshot? {
        guard let left = settledPath(of: dualPaneVC.leftPaneVC),
              let right = settledPath(of: dualPaneVC.rightPaneVC) else { return nil }
        return ComparePathSnapshot(leftPath: left, rightPath: right)
    }

    private func settledPath(of pane: PaneViewController) -> String? {
        guard let tab = session.activeTab(in: pane.side), pane.loadError == nil,
              pane.lastLoadedPath == tab.currentPath, pane.lastLoadedViewMode == tab.viewMode,
              runtimeState.compareLoadedPanes[pane.side] == PaneLoadStamp(pane: pane) else { return nil }
        if tab.viewMode == .column,
           pane.columnVC.columns.last?.directoryPath != DirectoryHistory.normalize(tab.currentPath) { return nil }
        return tab.currentPath
    }

    private func refuseStaleSync() {
        dualPaneVC.activePaneVC.showTransientStatus("Sync cancelled: folders changed or still loading. Try again after Compare updates.", duration: 3.5)
    }

    private func currentEntries(for pane: PaneViewController) -> [FileEntry] {
        guard let tab = session.activeTab(in: pane.side) else { return [] }
        switch tab.viewMode {
        case .list, .grid: return pane.entries
        case .column: return pane.columnVC.activeColumnAllEntries
        }
    }

    private func applyCompareStateToPanes() {
        let hideIdentical = runtimeState.isCompareEnabled && runtimeState.compareDifferencesOnly
        dualPaneVC.leftPaneVC.applyDiffOverlay(badges: runtimeState.leftDiffBadges, hideIdentical: hideIdentical)
        dualPaneVC.rightPaneVC.applyDiffOverlay(badges: runtimeState.rightDiffBadges, hideIdentical: hideIdentical)
    }

    @objc func syncCompareToOtherPaneAction(_ sender: Any?) {
        guard runtimeState.isCompareEnabled, !runtimeState.compareRecursive, let hostWindow = window else { return }
        guard let snapshot = runtimeState.compareSnapshot, snapshot == settledPanePaths() else {
            refuseStaleSync()
            return
        }
        let sourceSide = session.activePaneSide
        let destSide = sourceSide.other
        let sourcePath = sourceSide == .left ? snapshot.leftPath : snapshot.rightPath
        let destPath = destSide == .left ? snapshot.leftPath : snapshot.rightPath
        let sourcePane = dualPaneVC.paneVC(for: sourceSide)
        let destPane = dualPaneVC.paneVC(for: destSide)
        let badges = sourceSide == .left ? runtimeState.leftDiffBadges : runtimeState.rightDiffBadges
        let plan = DirectorySync.planSync(
            from: currentEntries(for: sourcePane),
            sourceDir: URL(fileURLWithPath: sourcePath),
            to: currentEntries(for: destPane),
            destDir: URL(fileURLWithPath: destPath),
            badges: badges
        )

        var notes: [String] = []
        if !plan.skippedCloudOnly.isEmpty { notes.append("\(plan.skippedCloudOnly.count) cloud-only file(s) skipped") }
        if !plan.skippedDirectories.isEmpty { notes.append("\(plan.skippedDirectories.count) folder(s) skipped") }
        let noteText = notes.isEmpty ? "" : "\n\n" + notes.joined(separator: " · ") + "."

        let alert = NSAlert()
        if plan.isEmpty {
            alert.alertStyle = .informational
            alert.messageText = "Nothing to Sync"
            alert.informativeText = "No newer or missing local files to copy to the other pane." + noteText
            alert.addButton(withTitle: "OK")
            alert.beginSheetModal(for: hostWindow)
            return
        }

        alert.alertStyle = .informational
        alert.messageText = "Sync Newer to Other Pane?"
        alert.informativeText = "Copy \(plan.copyNewCount) new file(s) and update \(plan.updateCount) file(s) (existing copies archived to \(DirectorySync.archiveFolderName)/)?\n\nDestination: \(destPath)" + noteText
        alert.addButton(withTitle: "Sync")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: hostWindow) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            // Remote commands can navigate the panes while this sheet is open.
            guard self.runtimeState.compareSnapshot == snapshot, self.settledPanePaths() == snapshot else {
                self.refuseStaleSync()
                return
            }
            FileTransferCenter.shared.runUncancellable {
                Result { try DirectorySync.execute(plan) }
            } onFinish: { [weak self] result in
                guard let self else { return }
                self.dualPaneVC.reloadAllVisiblePanes()
                switch result {
                case let .success(stats):
                    self.dualPaneVC.activePaneVC.showTransientStatus(
                        "Synced: \(stats.copied) copied, \(stats.updated) updated (\(stats.archived) archived)",
                        duration: 3.5
                    )
                case let .failure(error):
                    FileActionPrompts.showError(title: "Sync Failed", message: error.localizedDescription)
                }
            }
        }
    }
}

extension PaneViewController {
    func applyDiffOverlay(badges: [String: DiffBadge], hideIdentical: Bool) {
        diffBadges = badges
        hideIdenticalInCompare = hideIdentical
        guard let tab = session.activeTab(in: side) else { return }
        switch tab.viewMode {
        case .list:
            listVC.setDiffBadges(badges)
            applyCurrentFilter(preferredSelection: listVC.selectedEntries().first?.path)
        case .grid:
            gridVC.setDiffBadges(badges)
            applyCurrentFilter(preferredSelection: gridVC.selectedEntries().first?.path)
        case .column:
            columnVC.activeDiffBadges = badges
            columnVC.hideIdenticalInCompare = hideIdentical
            applyCurrentFilter(preferredSelection: columnVC.selectedEntries().first?.path)
        }
    }
}
