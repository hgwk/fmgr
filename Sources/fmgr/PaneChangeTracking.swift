import AppKit
import FmgrCore

extension PaneViewController {
    func applyRecentChanges(directory: String, entries: [FileEntry], fromWatcher: Bool) {
        changeTracker.update(directory: directory, entries: entries, fromWatcher: fromWatcher)
        let keys = changeTracker.activeKeys()
        pushRecentChangeKeys(keys)
        scheduleChangeExpiry()
    }

    func pushRecentChangeKeys(_ keys: Set<String>) {
        guard let tab = session.activeTab(in: side) else { return }
        switch tab.viewMode {
        case .list: listVC.setRecentChangeKeys(keys)
        case .column: columnVC.setRecentChangeKeys(keys)
        case .grid: gridVC.setRecentChangeKeys(keys)
        }
    }

    func scheduleChangeExpiry() {
        changeExpiryWork?.cancel()
        changeExpiryWork = nil
        guard let nextExpiry = changeTracker.earliestExpiration() else { return }
        let delay = max(0.05, nextExpiry.timeIntervalSinceNow)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.changeTracker.pruneExpired()
                self.pushRecentChangeKeys(self.changeTracker.activeKeys())
                self.scheduleChangeExpiry()
            }
        }
        changeExpiryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    @discardableResult
    func selectLatestChange() -> (name: String, isLive: Bool)? {
        guard let tab = session.activeTab(in: side) else { return nil }
        let source: [FileEntry]
        switch tab.viewMode {
        case .list, .grid: source = displayedEntries
        case .column: source = columnVC.activeColumnAllEntries
        }
        let livePath = changeTracker.latestChangedPath(in: source)
        let targetPath = livePath ?? RecentChangeTracker.mostRecentlyModifiedPath(in: source)
        guard let targetPath else { return nil }

        session.setSelectedPath(targetPath, in: side)
        switch tab.viewMode {
        case .list: _ = listVC.selectAndReveal(path: targetPath)
        case .column: _ = columnVC.selectAndReveal(path: targetPath)
        case .grid: _ = gridVC.selectAndReveal(path: targetPath)
        }
        let name = DirectoryHistory.displayTitle(for: targetPath)
        let isLive = livePath != nil
        showTransientStatus(isLive ? "Latest change: \(name)" : "Latest modified: \(name)")
        return (name, isLive)
    }
}
