import AppKit
import FmgrCore

@MainActor
final class CommandPaletteController: NSWindowController, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private static var activeController: CommandPaletteController?

    private let allCommands: [CollectedCommand]
    private var commandsByID: [String: CollectedCommand] = [:]
    private var displayedItems: [CommandPaletteItem] = []
    private weak var hostWindow: NSWindow?

    private let effectView = NSVisualEffectView()
    private let searchWell = NSView()
    private let searchField = NSTextField()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private let emptyLabel = NSTextField(labelWithString: "No matching commands")
    private let hintLabel = NSTextField(labelWithString: "↩ Run   ↑↓ Navigate   Esc Close")
    private var isDismissing = false

    static func toggle(relativeTo parent: NSWindow?) {
        if let existing = activeController, existing.window?.isVisible == true {
            existing.dismiss(restoreFocus: true)
            return
        }
        // Snapshot menu items BEFORE the palette steals key focus from the document window.
        let collected = CommandPaletteMenuCollector.collect(from: NSApp.mainMenu)
        let controller = CommandPaletteController(commands: collected, hostWindow: parent)
        activeController = controller
        controller.present(relativeTo: parent)
    }

    init(commands: [CollectedCommand], hostWindow: NSWindow?) {
        self.allCommands = commands
        self.hostWindow = hostWindow
        for entry in commands { commandsByID[entry.paletteItem.id] = entry }
        let panel = CommandPalettePanel(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 396),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        super.init(window: panel)
        panel.delegate = self
        setupUI(in: panel)
        applyFilter(query: "")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func present(relativeTo parent: NSWindow?) {
        refreshChrome()
        if let panel = window, let parent {
            let parentFrame = parent.frame
            let x = parentFrame.midX - panel.frame.width / 2
            let y = parentFrame.maxY - panel.frame.height - 84
            panel.setFrameOrigin(NSPoint(x: x, y: max(parentFrame.minY + 40, y)))
        }
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(searchField)
    }

    func setQuery(_ query: String) {
        searchField.stringValue = query
        applyFilter(query: query)
    }

    func dismiss(restoreFocus: Bool) {
        guard !isDismissing else { return }
        isDismissing = true
        let parent = hostWindow
        window?.orderOut(nil)
        if Self.activeController === self {
            Self.activeController = nil
        }
        if restoreFocus {
            parent?.makeKeyAndOrderFront(nil)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        dismiss(restoreFocus: false)
    }

    func controlTextDidChange(_ obj: Notification) {
        applyFilter(query: searchField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss(restoreFocus: true); return true
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(delta: 1); return true
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(delta: -1); return true
        case #selector(NSResponder.insertNewline(_:)):
            invokeSelected(); return true
        default:
            return false
        }
    }

    private func applyFilter(query: String) {
        let items = allCommands.map(\.paletteItem)
        displayedItems = CommandPaletteMatcher.filter(items: items, query: query)
        emptyLabel.isHidden = !displayedItems.isEmpty
        tableView.reloadData()
        if let firstEnabled = displayedItems.firstIndex(where: \.isEnabled) {
            tableView.selectRowIndexes(IndexSet(integer: firstEnabled), byExtendingSelection: false)
            tableView.scrollRowToVisible(firstEnabled)
        } else if !displayedItems.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            tableView.scrollRowToVisible(0)
        }
    }

    private func moveSelection(delta: Int) {
        guard !displayedItems.isEmpty else { return }
        let count = displayedItems.count
        let current = tableView.selectedRow < 0 ? 0 : tableView.selectedRow
        let next = (current + delta + count) % count
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    private func invokeSelected() {
        let row = tableView.selectedRow
        guard displayedItems.indices.contains(row) else { return }
        let item = displayedItems[row]
        guard item.isEnabled, let command = commandsByID[item.id] else { return }
        dismiss(restoreFocus: true)
        DispatchQueue.main.async {
            NSApp.sendAction(command.action, to: command.explicitTarget, from: command.probeItem)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { displayedItems.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        CommandPaletteRowContainerView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard displayedItems.indices.contains(row) else { return nil }
        let id = NSUserInterfaceItemIdentifier("paletteRow")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? CommandPaletteRowView)
            ?? CommandPaletteRowView(identifier: id)
        cell.configure(item: displayedItems[row])
        return cell
    }

    private func refreshChrome() {
        FmgrTheme.applyHairlineBorder(effectView.layer, cornerRadius: 10, color: FmgrTheme.hairlineStrong, borderWidth: 0.5, appearance: effectView.effectiveAppearance)
        FmgrTheme.applyRecessedWell(searchWell.layer, cornerRadius: 7, borderWidth: 0.5, appearance: effectView.effectiveAppearance)
    }

    private func setupUI(in panel: NSPanel) {
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.masksToBounds = true

        searchWell.wantsLayer = true
        searchWell.translatesAutoresizingMaskIntoConstraints = false
        searchField.placeholderString = "Run a command…"
        searchField.font = .systemFont(ofSize: 15, weight: .regular)
        searchField.textColor = .labelColor
        searchField.isBordered = false
        searchField.focusRingType = .none
        searchField.drawsBackground = false
        searchField.delegate = self
        searchField.setAccessibilityLabel("Search commands")
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchWell.addSubview(searchField)

        let topSep = FmgrTheme.hairlineView(horizontal: true)
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("command"))
        col.width = 560
        tableView.addTableColumn(col)
        tableView.headerView = nil
        tableView.rowHeight = 36
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.delegate = self
        tableView.dataSource = self
        tableView.target = self
        tableView.doubleAction = #selector(rowDoubleClicked)

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        emptyLabel.textColor = FmgrTheme.secondaryInk
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        let bottomSep = FmgrTheme.hairlineView(horizontal: true)
        hintLabel.font = FmgrTheme.monoDigit(size: 10.5)
        hintLabel.textColor = FmgrTheme.secondaryInk
        hintLabel.alignment = .center
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        for sub in [searchWell, topSep, scrollView, emptyLabel, bottomSep, hintLabel] { effectView.addSubview(sub) }
        NSLayoutConstraint.activate([
            searchWell.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 12),
            searchWell.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -12),
            searchWell.topAnchor.constraint(equalTo: effectView.topAnchor, constant: 12),
            searchWell.heightAnchor.constraint(equalToConstant: 34),
            searchField.leadingAnchor.constraint(equalTo: searchWell.leadingAnchor, constant: 10),
            searchField.trailingAnchor.constraint(equalTo: searchWell.trailingAnchor, constant: -10),
            searchField.centerYAnchor.constraint(equalTo: searchWell.centerYAnchor),
            topSep.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
            topSep.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
            topSep.topAnchor.constraint(equalTo: searchWell.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topSep.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomSep.topAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            bottomSep.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
            bottomSep.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
            bottomSep.bottomAnchor.constraint(equalTo: hintLabel.topAnchor, constant: -6),
            hintLabel.leadingAnchor.constraint(equalTo: effectView.leadingAnchor, constant: 12),
            hintLabel.trailingAnchor.constraint(equalTo: effectView.trailingAnchor, constant: -12),
            hintLabel.bottomAnchor.constraint(equalTo: effectView.bottomAnchor, constant: -7),
        ])
        panel.contentView = effectView
        refreshChrome()
    }

    @objc private func rowDoubleClicked() { invokeSelected() }
}

private final class CommandPalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
