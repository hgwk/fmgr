import AppKit
import FmgrCore

extension SubtreeSearchPanelController {
    func scheduleSearch() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.runSearch() }
        }
        debounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    func runSearch() {
        stopQuery()
        let recency = SearchRecency.allCases.indices.contains(recencyPopup.indexOfSelectedItem)
            ? SearchRecency.allCases[recencyPopup.indexOfSelectedItem] : .anyTime
        let options = SubtreeSearchOptions(query: searchField.stringValue, fileExtension: extField.stringValue, recency: recency)
        guard let predicate = SubtreeSearchQuery.buildPredicate(options: options) else {
            results = []
            statusLabel.stringValue = SubtreeSearchTableView.EmptyState.idle.statusText
            tableView.setEmptyState(.idle)
            tableView.reloadData()
            return
        }

        let query = NSMetadataQuery()
        query.predicate = predicate
        query.searchScopes = [scopeURL.resolvingSymlinksInPath()]
        query.sortDescriptors = [NSSortDescriptor(key: kMDItemFSContentChangeDate as String, ascending: false)]
        activeQuery = query
        results = []
        statusLabel.stringValue = SubtreeSearchTableView.EmptyState.searching.statusText
        tableView.setEmptyState(.searching)
        tableView.reloadData()

        let center = NotificationCenter.default
        queryObservers = [
            center.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.collectResults(finished: true) }
            },
            center.addObserver(forName: .NSMetadataQueryDidUpdate, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.collectResults(finished: false) }
            },
        ]
        query.start()
    }

    func collectResults(finished: Bool) {
        guard let query = activeQuery else { return }
        query.disableUpdates()
        let total = query.resultCount
        var collected: [SubtreeHit] = []
        collected.reserveCapacity(min(total, Self.maxResults))
        for idx in 0..<min(total, Self.maxResults) {
            guard let item = query.result(at: idx) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
            let url = URL(fileURLWithPath: path)
            let modified = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date
            collected.append(SubtreeHit(
                url: url,
                name: url.lastPathComponent,
                relativePath: SubtreeSearchQuery.relativePath(of: url, under: scopeURL),
                modifiedAt: modified
            ))
        }
        query.enableUpdates()
        results = collected
        if finished && total == 0 {
            statusLabel.stringValue = SubtreeSearchTableView.EmptyState.noMatches.statusText
            tableView.setEmptyState(.noMatches)
        } else if total > Self.maxResults {
            statusLabel.stringValue = "\(total) results (showing first \(Self.maxResults))"
            tableView.setEmptyState(nil)
        } else {
            statusLabel.stringValue = "\(total) \(total == 1 ? "result" : "results")"
            tableView.setEmptyState(total == 0 ? .searching : nil)
        }
        tableView.reloadData()
        if tableView.selectedRow < 0 && !results.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }

    func stopQuery() {
        debounceWork?.cancel()
        debounceWork = nil
        if let query = activeQuery {
            query.stop()
            activeQuery = nil
        }
        let center = NotificationCenter.default
        for observer in queryObservers { center.removeObserver(observer) }
        queryObservers.removeAll()
    }
}
