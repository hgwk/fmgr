import AppKit
import FmgrCore

@MainActor
final class SubtreeSearchPanelController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSSearchFieldDelegate, NSWindowDelegate {
    private static let maxResults = 200
    private let scopeURL: URL
    private let onOpen: (URL, QuickJumpPanelController.OpenDestination) -> Void
    private let onQuickLook: (([URL]) -> Void)?

    private let searchField = NSSearchField()
    private let extField = NSTextField()
    private let recencyPopup = NSPopUpButton()
    private let statusLabel = NSTextField(labelWithString: "")
    private let tableView = SubtreeSearchTableView()

    private var results: [SubtreeHit] = []
    private var activeQuery: NSMetadataQuery?
    private var queryObservers: [any NSObjectProtocol] = []
    private var debounceWork: DispatchWorkItem?
    private var selfRetain: SubtreeSearchPanelController?

    init(
        scopeURL: URL,
        onOpen: @escaping (URL, QuickJumpPanelController.OpenDestination) -> Void,
        onQuickLook: (([URL]) -> Void)? = nil
    ) {
        self.scopeURL = scopeURL
        self.onOpen = onOpen
        self.onQuickLook = onQuickLook
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.minSize = NSSize(width: 480, height: 320)
        panel.title = "Find in Subfolders — \(DirectoryHistory.displayTitle(for: scopeURL.path))"
        super.init(window: panel)
        panel.delegate = self
        buildUI(in: panel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func present(over hostWindow: NSWindow) {
        guard let sheet = window else { return }
        selfRetain = self
        hostWindow.beginSheet(sheet) { [weak self] _ in
            self?.stopQuery()
            self?.selfRetain = nil
        }
        sheet.makeFirstResponder(searchField)
    }

    func windowWillClose(_ notification: Notification) { stopQuery() }

    private func buildUI(in panel: NSWindow) {
        let root = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        panel.contentView = root

        searchField.placeholderString = "Search in \(DirectoryHistory.displayTitle(for: scopeURL.path))…"
        searchField.setAccessibilityLabel("Search subfolders")
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        extField.placeholderString = "ext (e.g. pdf)"
        extField.setAccessibilityLabel("File extension filter")
        extField.toolTip = "Filter by file extension (e.g. pdf, md)"
        extField.font = FmgrTheme.monoDigit(size: 11.5)
        extField.delegate = self
        extField.translatesAutoresizingMaskIntoConstraints = false
        extField.widthAnchor.constraint(equalToConstant: 100).isActive = true

        for option in SearchRecency.allCases { recencyPopup.addItem(withTitle: option.label) }
        recencyPopup.setAccessibilityLabel("Modified date filter")
        recencyPopup.toolTip = "Filter by modification date"
        recencyPopup.target = self
        recencyPopup.action = #selector(filterChanged)
        recencyPopup.translatesAutoresizingMaskIntoConstraints = false

        let controls = NSStackView(views: [searchField, extField, recencyPopup])
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = 8
        controls.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.stringValue = "Enter a name, extension, or recency filter"
        statusLabel.font = FmgrTheme.monoDigit(size: 11)
        statusLabel.textColor = FmgrTheme.secondaryInk
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("hit"))
        col.resizingMask = .autoresizingMask
        tableView.addTableColumn(col)
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.headerView = nil
        tableView.rowHeight = 40
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsEmptySelection = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked)
        tableView.onKeyAction = { [weak self] event in self?.handleTableKey(event) ?? false }
        tableView.setAccessibilityLabel("Subfolder search results")
        scroll.documentView = tableView

        let hint = NSTextField(labelWithString: "↩ Open  ·  ⌘↩ New Tab  ·  ⌥↩ Other Pane  ·  Space Quick Look  ·  Esc Close")
        hint.font = .systemFont(ofSize: 10.5)
        hint.textColor = FmgrTheme.secondaryInk
        hint.translatesAutoresizingMaskIntoConstraints = false

        let closeButton = NSButton(title: "Close", target: self, action: #selector(closeClicked))
        closeButton.keyEquivalent = "\u{1b}"
        closeButton.bezelStyle = .rounded
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        for sub in [controls, statusLabel, scroll, hint, closeButton] { root.addSubview(sub) }
        tableView.installEmptyState(in: root, centeredIn: scroll)
        NSLayoutConstraint.activate([
            controls.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            controls.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            controls.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),

            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            statusLabel.topAnchor.constraint(equalTo: controls.bottomAnchor, constant: 6),

            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            scroll.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: closeButton.topAnchor, constant: -12),

            hint.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            hint.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            closeButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
        ])
    }

    func controlTextDidChange(_ obj: Notification) { scheduleSearch() }
    @objc private func filterChanged() { scheduleSearch() }

    private func scheduleSearch() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.runSearch() }
        }
        debounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func runSearch() {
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

    private func collectResults(finished: Bool) {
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

    private func stopQuery() {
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

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)): moveSelection(delta: 1); return true
        case #selector(NSResponder.moveUp(_:)): moveSelection(delta: -1); return true
        case #selector(NSResponder.insertNewline(_:)): openSelected(with: NSApp.currentEvent?.modifierFlags ?? []); return true
        case #selector(NSResponder.cancelOperation(_:)): closeClicked(); return true
        default: return false
        }
    }

    private func handleTableKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 { closeClicked(); return true }
        if event.keyCode == 36 || event.keyCode == 76 { openSelected(with: event.modifierFlags); return true }
        if event.keyCode == 49, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            let row = tableView.selectedRow
            if row >= 0, results.indices.contains(row) { onQuickLook?([results[row].url]) }
            return true
        }
        return false
    }

    private func moveSelection(delta: Int) {
        guard !results.isEmpty else { return }
        let cur = tableView.selectedRow
        let next = min(max(0, (cur < 0 ? -1 : cur) + delta), results.count - 1)
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    private func openSelected(with flags: NSEvent.ModifierFlags) {
        let row = tableView.selectedRow
        guard row >= 0, results.indices.contains(row) else { return }
        let url = results[row].url
        let mods = flags.intersection(.deviceIndependentFlagsMask)
        let dest: QuickJumpPanelController.OpenDestination = mods.contains(.command) ? .newTab : (mods.contains(.option) ? .otherPane : .activeTab)
        closeClicked()
        onOpen(url, dest)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard results.indices.contains(row) else { return nil }
        let hit = results[row]
        let stamp = hit.modifiedAt.map { SubtreeSearchFormatting.dateFormatter.string(from: $0) } ?? ""
        return SubtreeHitRowView(hit: hit, timestamp: stamp)
    }

    @objc private func rowDoubleClicked() { openSelected(with: NSApp.currentEvent?.modifierFlags ?? []) }
    @objc private func closeClicked() {
        stopQuery()
        guard let sheet = window else { return }
        sheet.sheetParent?.endSheet(sheet)
    }
}
