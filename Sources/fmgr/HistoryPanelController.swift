import AppKit
import FmgrCore

@MainActor
final class HistoryPanelController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let session: SessionController
    private let onOpen: (String, QuickJumpPanelController.OpenDestination) -> Void
    private let searchField = NSSearchField()
    private let countLabel = NSTextField(labelWithString: "")
    private let clearButton = NSButton(title: "Clear History", target: nil, action: nil)
    private let emptyLabel = NSTextField(labelWithString: "")
    private let tableView = HistoryTableView()
    private var allEntries: [VisitEntry] = []
    private var filteredEntries: [VisitEntry] = []
    private var selfRetain: HistoryPanelController?

    private static let dateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        return fmt
    }()

    init(session: SessionController, onOpen: @escaping (String, QuickJumpPanelController.OpenDestination) -> Void) {
        self.session = session
        self.onOpen = onOpen
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 460),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Visit History"
        super.init(window: panel)
        buildUI(in: panel)
        reloadEntries()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func present(over hostWindow: NSWindow) {
        guard let sheet = window else { return }
        selfRetain = self
        hostWindow.beginSheet(sheet) { [weak self] _ in
            self?.selfRetain = nil
        }
        sheet.makeFirstResponder(searchField)
    }

    private func buildUI(in panel: NSWindow) {
        let root = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        panel.contentView = root

        searchField.placeholderString = "Filter history…"
        searchField.setAccessibilityLabel("Filter visit history")
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false

        countLabel.font = FmgrTheme.monoDigit(size: 11)
        countLabel.textColor = FmgrTheme.secondaryInk
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        clearButton.bezelStyle = .rounded
        clearButton.font = .systemFont(ofSize: 11.5)
        clearButton.target = self
        clearButton.action = #selector(clearClicked)
        clearButton.translatesAutoresizingMaskIntoConstraints = false

        let header = NSStackView(views: [searchField, countLabel, clearButton])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 10
        header.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("history"))
        col.width = 540
        tableView.addTableColumn(col)
        tableView.headerView = nil
        tableView.rowHeight = 40
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsEmptySelection = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked)
        tableView.onKeyAction = { [weak self] event in self?.handleTableKey(event) ?? false }
        tableView.setAccessibilityLabel("Visited folders")
        scroll.documentView = tableView

        emptyLabel.font = .systemFont(ofSize: 12.5)
        emptyLabel.textColor = FmgrTheme.secondaryInk
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        let hint = NSTextField(labelWithString: "↩ Open  ·  ⌘↩ New Tab  ·  ⌥↩ Other Pane  ·  Esc Close")
        hint.font = .systemFont(ofSize: 10.5)
        hint.textColor = FmgrTheme.secondaryInk
        hint.translatesAutoresizingMaskIntoConstraints = false

        let closeButton = NSButton(title: "Close", target: self, action: #selector(closeClicked))
        closeButton.keyEquivalent = "\u{1b}"
        closeButton.bezelStyle = .rounded
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        for sub in [header, scroll, emptyLabel, hint, closeButton] { root.addSubview(sub) }
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),

            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            scroll.bottomAnchor.constraint(equalTo: closeButton.topAnchor, constant: -12),
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),

            hint.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            hint.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            closeButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
        ])
    }

    private func reloadEntries() {
        allEntries = session.snapshot.visitHistory.entries.sorted { $0.lastVisitedAt > $1.lastVisitedAt }
        applyFilter()
    }

    private func applyFilter() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            filteredEntries = allEntries
        } else {
            let lower = query.lowercased()
            filteredEntries = allEntries.filter { entry in
                let title = DirectoryHistory.displayTitle(for: entry.path).lowercased()
                return title.contains(lower)
                    || entry.path.lowercased().contains(lower)
                    || FuzzyMatcher.score(query: query, candidate: entry.path) != nil
            }
        }
        countLabel.stringValue = "\(filteredEntries.count) \(filteredEntries.count == 1 ? "entry" : "entries")"
        clearButton.isEnabled = !allEntries.isEmpty
        emptyLabel.isHidden = !filteredEntries.isEmpty
        emptyLabel.stringValue = allEntries.isEmpty ? "No visit history yet" : "No matching folders"
        tableView.usesAlternatingRowBackgroundColors = !filteredEntries.isEmpty
        tableView.reloadData()
        if !filteredEntries.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }

    func controlTextDidChange(_ obj: Notification) { applyFilter() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(delta: 1); return true
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(delta: -1); return true
        case #selector(NSResponder.insertNewline(_:)):
            openSelected(with: NSApp.currentEvent?.modifierFlags ?? []); return true
        case #selector(NSResponder.cancelOperation(_:)):
            closeClicked(); return true
        default:
            return false
        }
    }

    private func handleTableKey(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 { closeClicked(); return true }
        if event.keyCode == 36 || event.keyCode == 76 {
            openSelected(with: event.modifierFlags); return true
        }
        return false
    }

    private func moveSelection(delta: Int) {
        guard !filteredEntries.isEmpty else { return }
        let cur = tableView.selectedRow
        let next = min(max(0, (cur < 0 ? -1 : cur) + delta), filteredEntries.count - 1)
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    private func openSelected(with flags: NSEvent.ModifierFlags) {
        let row = tableView.selectedRow
        guard row >= 0, filteredEntries.indices.contains(row) else { return }
        let path = filteredEntries[row].path
        let mods = flags.intersection(.deviceIndependentFlagsMask)
        let dest: QuickJumpPanelController.OpenDestination = mods.contains(.command) ? .newTab : (mods.contains(.option) ? .otherPane : .activeTab)
        closeClicked()
        onOpen(path, dest)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { filteredEntries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard filteredEntries.indices.contains(row) else { return nil }
        let entry = filteredEntries[row]
        return HistoryRowView(entry: entry, timestamp: Self.dateFormatter.string(from: entry.lastVisitedAt))
    }

    @objc private func rowDoubleClicked() {
        openSelected(with: NSApp.currentEvent?.modifierFlags ?? [])
    }

    @objc private func clearClicked() {
        guard let sheet = window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Clear Visit History?"
        alert.informativeText = "All \(allEntries.count) visited folder records will be removed. Your bookmarks and open tabs are unaffected."
        alert.addButton(withTitle: "Clear History")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: sheet) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.session.clearVisitHistory()
            self?.reloadEntries()
        }
    }

    @objc private func closeClicked() {
        guard let sheet = window else { return }
        sheet.sheetParent?.endSheet(sheet)
    }
}

@MainActor
private final class HistoryTableView: NSTableView {
    var onKeyAction: ((NSEvent) -> Bool)?
    override func keyDown(with event: NSEvent) {
        if onKeyAction?(event) == true { return }
        super.keyDown(with: event)
    }
}

@MainActor
private final class HistoryRowView: NSView {
    init(entry: VisitEntry, timestamp: String) {
        super.init(frame: .zero)
        toolTip = entry.path
        let icon = NSImageView(image: NSImage(systemSymbolName: "folder", accessibilityDescription: nil)!)
        icon.contentTintColor = FmgrTheme.secondaryInk
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        icon.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: DirectoryHistory.displayTitle(for: entry.path))
        title.font = .systemFont(ofSize: 12.5, weight: .medium)
        title.lineBreakMode = .byTruncatingMiddle

        let path = NSTextField(labelWithString: VisitHistory.compactPath(entry.path))
        path.font = FmgrTheme.monoDigit(size: 10)
        path.textColor = FmgrTheme.secondaryInk
        path.lineBreakMode = .byTruncatingHead

        let textStack = NSStackView(views: [title, path])
        textStack.orientation = .vertical; textStack.alignment = .leading; textStack.spacing = 1
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let count = NSTextField(labelWithString: "×\(entry.count)")
        count.font = FmgrTheme.monoDigit(size: 10.5, weight: .semibold)
        count.textColor = FmgrTheme.accentText
        count.setContentHuggingPriority(.required, for: .horizontal)
        count.translatesAutoresizingMaskIntoConstraints = false

        let time = NSTextField(labelWithString: timestamp)
        time.font = FmgrTheme.monoDigit(size: 10.5)
        time.textColor = FmgrTheme.secondaryInk
        time.setContentHuggingPriority(.required, for: .horizontal)
        time.translatesAutoresizingMaskIntoConstraints = false

        for sub in [icon, textStack, count, time] { addSubview(sub) }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            textStack.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: count.leadingAnchor, constant: -10),
            textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            count.trailingAnchor.constraint(equalTo: time.leadingAnchor, constant: -10),
            count.centerYAnchor.constraint(equalTo: centerYAnchor),
            time.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            time.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
}
