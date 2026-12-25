import AppKit
import FmgrCore

@MainActor
enum CompareRuntime {
    static var isEnabled = false
    static var differencesOnly = false
    static var generation = 0
    static var lastSummary: DiffSummary?
    static var leftBadges: [String: DiffBadge] = [:]
    static var rightBadges: [String: DiffBadge] = [:]
}

extension MainWindowController {
    func wireCompare() {
        dualPaneVC.onPaneEntriesLoaded = { [weak self] in
            self?.refreshCompareIfActive()
        }
    }

    @objc func toggleCompareModeAction(_ sender: Any?) {
        if CompareRuntime.isEnabled {
            CompareRuntime.isEnabled = false
            CompareRuntime.differencesOnly = false
            CompareRuntime.generation += 1
            CompareRuntime.leftBadges = [:]
            CompareRuntime.rightBadges = [:]
            CompareRuntime.lastSummary = nil
            applyCompareStateToPanes()
            dualPaneVC.activePaneVC.showTransientStatus("Compare mode off")
        } else {
            enableCompareMode()
        }
    }

    @objc func toggleDifferencesOnlyAction(_ sender: Any?) {
        if !CompareRuntime.isEnabled {
            CompareRuntime.differencesOnly = true
            enableCompareMode()
            return
        }
        CompareRuntime.differencesOnly.toggle()
        applyCompareStateToPanes()
        let msg = CompareRuntime.differencesOnly ? "Showing differences only" : "Showing all items"
        dualPaneVC.activePaneVC.showTransientStatus(msg)
    }

    func enableCompareMode() {
        CompareRuntime.isEnabled = true
        if !session.activeWorkspace.splitEnabled {
            session.setSplitEnabled(true)
        }
        refreshCompareIfActive()
    }

    func refreshCompareIfActive() {
        guard CompareRuntime.isEnabled else { return }
        let leftEntries = currentEntries(for: dualPaneVC.leftPaneVC)
        let rightEntries = currentEntries(for: dualPaneVC.rightPaneVC)
        CompareRuntime.generation += 1
        let gen = CompareRuntime.generation

        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) {
                DirectoryDiff.compare(left: leftEntries, right: rightEntries)
            }.value
            guard let self, CompareRuntime.isEnabled, CompareRuntime.generation == gen else { return }
            CompareRuntime.leftBadges = outcome.leftBadges
            CompareRuntime.rightBadges = outcome.rightBadges
            CompareRuntime.lastSummary = outcome.summary
            self.applyCompareStateToPanes()
            self.dualPaneVC.activePaneVC.showTransientStatus("Diff: \(outcome.summary.compactText)", duration: 3.5)
        }
    }

    private func currentEntries(for pane: PaneViewController) -> [FileEntry] {
        guard let tab = session.activeTab(in: pane.side) else { return [] }
        switch tab.viewMode {
        case .list, .grid: return pane.entries
        case .column: return pane.columnVC.activeColumnAllEntries
        }
    }

    private func applyCompareStateToPanes() {
        let hideIdentical = CompareRuntime.isEnabled && CompareRuntime.differencesOnly
        dualPaneVC.leftPaneVC.applyDiffOverlay(badges: CompareRuntime.leftBadges, hideIdentical: hideIdentical)
        dualPaneVC.rightPaneVC.applyDiffOverlay(badges: CompareRuntime.rightBadges, hideIdentical: hideIdentical)
    }

    @objc func syncCompareToOtherPaneAction(_ sender: Any?) {
        guard CompareRuntime.isEnabled, let hostWindow = window else { return }
        let sourceSide = session.activePaneSide
        let destSide = sourceSide.other
        guard let sourcePath = session.activeTab(in: sourceSide)?.currentPath,
              let destPath = session.activeTab(in: destSide)?.currentPath else { return }
        let sourcePane = dualPaneVC.paneVC(for: sourceSide)
        let destPane = dualPaneVC.paneVC(for: destSide)
        let badges = sourceSide == .left ? CompareRuntime.leftBadges : CompareRuntime.rightBadges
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
        alert.informativeText = "Copy \(plan.copyNewCount) new file(s) and update \(plan.updateCount) file(s) (existing copies archived to \(DirectorySync.archiveFolderName)/)?" + noteText
        alert.addButton(withTitle: "Sync")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: hostWindow) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            Task { @MainActor [weak self] in
                let result = await Task.detached(priority: .userInitiated) {
                    Result { try DirectorySync.execute(plan) }
                }.value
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
            columnVC.columns.last?.setDiffBadges(badges)
            if hideIdentical {
                let filtered = columnVC.activeColumnAllEntries.filter {
                    badges[DirectoryDiff.canonicalKey($0.name)] != .identical
                }
                columnVC.columns.last?.updateEntries(filtered, selectedPath: columnVC.selectedEntries().first?.path)
            } else {
                applyCurrentFilter(preferredSelection: columnVC.selectedEntries().first?.path)
            }
        }
    }
}
