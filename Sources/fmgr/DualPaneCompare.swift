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
