import AppKit
import FmgrCore

@MainActor
final class TerminalPanePopoverController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSPopoverDelegate {
    private static var lastAtPrefix = false

    private let popover = NSPopover()
    private let targetURLs: [URL]
    private let onStatus: (String) -> Void
    private let tableView = TerminalPaneTableView()
    private let scrollView = NSScrollView()
    private let emptyLabel = NSTextField(labelWithString: "Loading panes…")
    private let copyFallbackButton = NSButton(title: "Copy Paths", target: nil, action: nil)
    private let atPrefixCheckbox = NSButton(checkboxWithTitle: "Prefix with @", target: nil, action: nil)
    private let refreshButton = NSButton()
    private let preloadedPanes: [TerminalPaneInfo]?
    private var panes: [TerminalPaneInfo] = []
    private var tableHeightConstraint: NSLayoutConstraint!
    private var loadGeneration = 0

    init(urls: [URL], preloadedPanes: [TerminalPaneInfo]? = nil, onStatus: @escaping (String) -> Void) {
        self.targetURLs = urls
        self.preloadedPanes = preloadedPanes
        self.onStatus = onStatus
        super.init(nibName: nil, bundle: nil)
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func present(relativeTo anchorView: NSView) {
        let bounds = anchorView.bounds
        popover.show(relativeTo: bounds, of: anchorView, preferredEdge: .maxY)
        if let preloadedPanes {
            applyPanes(preloadedPanes)
        } else {
            loadPanes()
        }
        view.window?.makeFirstResponder(tableView)
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 180))

        let title = NSTextField(labelWithString: "Send to Terminal Pane")
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.translatesAutoresizingMaskIntoConstraints = false

        refreshButton.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh")
        refreshButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
        refreshButton.isBordered = false
        refreshButton.contentTintColor = FmgrTheme.secondaryInk
        refreshButton.toolTip = "Refresh panes"
        refreshButton.target = self
        refreshButton.action = #selector(refreshClicked)
        refreshButton.translatesAutoresizingMaskIntoConstraints = false

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("pane"))
        col.resizingMask = .autoresizingMask
        tableView.addTableColumn(col)
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.headerView = nil
        tableView.rowHeight = 32
        tableView.backgroundColor = .clear
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked)
        tableView.onReturn = { [weak self] in self?.sendToSelectedRow() }
        tableView.onEscape = { [weak self] in self?.popover.performClose(nil) }
        tableView.setAccessibilityLabel("Available terminal panes")

        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.documentView = tableView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        tableHeightConstraint = scrollView.heightAnchor.constraint(equalToConstant: 72)

        emptyLabel.font = .systemFont(ofSize: 11.5)
        emptyLabel.textColor = FmgrTheme.secondaryInk
        emptyLabel.alignment = .center
        emptyLabel.lineBreakMode = .byWordWrapping
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        copyFallbackButton.bezelStyle = .rounded
        copyFallbackButton.controlSize = .small
        copyFallbackButton.target = self
        copyFallbackButton.action = #selector(copyPathsFallbackClicked)
        copyFallbackButton.isHidden = true
        copyFallbackButton.translatesAutoresizingMaskIntoConstraints = false

        atPrefixCheckbox.state = Self.lastAtPrefix ? .on : .off
        atPrefixCheckbox.font = .systemFont(ofSize: 11.5)
        atPrefixCheckbox.toolTip = "Prefix each sent path with @"
        atPrefixCheckbox.setAccessibilityLabel("Prefix sent paths with @")
        atPrefixCheckbox.target = self
        atPrefixCheckbox.action = #selector(atPrefixToggled)
        atPrefixCheckbox.translatesAutoresizingMaskIntoConstraints = false

        let countText = "\(targetURLs.count) \(targetURLs.count == 1 ? "path" : "paths")"
        let countLabel = NSTextField(labelWithString: countText)
        countLabel.font = FmgrTheme.monoDigit(size: 10.5)
        countLabel.textColor = FmgrTheme.secondaryInk
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        let topRule = FmgrTheme.hairlineView(horizontal: true)
        let bottomRule = FmgrTheme.hairlineView(horizontal: true)

        for sub in [title, refreshButton, topRule, scrollView, emptyLabel, copyFallbackButton, bottomRule, atPrefixCheckbox, countLabel] {
            root.addSubview(sub)
        }
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 280),
            title.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            title.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            refreshButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            refreshButton.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            refreshButton.widthAnchor.constraint(equalToConstant: 20),
            refreshButton.heightAnchor.constraint(equalToConstant: 20),

            topRule.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            topRule.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            topRule.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),

            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topRule.bottomAnchor, constant: 4),
            tableHeightConstraint,

            emptyLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            emptyLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor, constant: -10),
            copyFallbackButton.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            copyFallbackButton.topAnchor.constraint(equalTo: emptyLabel.bottomAnchor, constant: 6),

            bottomRule.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bottomRule.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bottomRule.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: 4),

            atPrefixCheckbox.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            atPrefixCheckbox.topAnchor.constraint(equalTo: bottomRule.bottomAnchor, constant: 8),
            atPrefixCheckbox.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10),
            countLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            countLabel.centerYAnchor.constraint(equalTo: atPrefixCheckbox.centerYAnchor),
        ])
        view = root
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
    }

    @objc private func refreshClicked() { loadPanes() }
    @objc private func atPrefixToggled() { Self.lastAtPrefix = (atPrefixCheckbox.state == .on) }
    @objc private func rowClicked() { sendToSelectedRow() }
    @objc private func copyPathsFallbackClicked() {
        let payload = TerminalPaneBridge.formatPathsPayload(targetURLs, atPrefix: atPrefixCheckbox.state == .on)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(payload, forType: .string)
        let noun = targetURLs.count == 1 ? "path" : "paths"
        popover.performClose(nil)
        onStatus("Copied \(targetURLs.count) \(noun) (no active rex/tmux panes)")
    }

    private func applyPanes(_ found: [TerminalPaneInfo]) {
        panes = found
        emptyLabel.stringValue = "No active rex/tmux panes"
        emptyLabel.isHidden = !found.isEmpty
        copyFallbackButton.isHidden = !found.isEmpty
        tableHeightConstraint.constant = found.isEmpty ? 72 : min(220, max(56, CGFloat(found.count) * 32))
        tableView.reloadData()
        if !found.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }

    private func loadPanes() {
        loadGeneration += 1
        let gen = loadGeneration
        emptyLabel.stringValue = "Loading panes…"
        emptyLabel.isHidden = !panes.isEmpty
        copyFallbackButton.isHidden = true
        Task { @MainActor [weak self] in
            let found = await Task.detached(priority: .userInitiated) {
                TerminalPaneBridge.listAllPanes()
            }.value
            guard let self, self.loadGeneration == gen else { return }
            self.applyPanes(found)
        }
    }

    private func sendToSelectedRow() {
        let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
        guard panes.indices.contains(row) else { return }
        let pane = panes[row]
        let urls = targetURLs
        let atPrefix = (atPrefixCheckbox.state == .on)
        popover.performClose(nil)
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try TerminalPaneBridge.sendPaths(urls, to: pane, atPrefix: atPrefix) }
            }.value
            switch result {
            case .success:
                let noun = urls.count == 1 ? "path" : "paths"
                self?.onStatus("Sent \(urls.count) \(noun) to \(pane.label)")
            case let .failure(error):
                self?.onStatus("Send failed: \(error.localizedDescription)")
            }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { panes.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard panes.indices.contains(row) else { return nil }
        let pane = panes[row]
        let cell = NSView()
        let icon = NSImageView(image: NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)!)
        icon.contentTintColor = FmgrTheme.accentText
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        icon.translatesAutoresizingMaskIntoConstraints = false
        let label = NSTextField(labelWithString: pane.displayTitle)
        label.font = FmgrTheme.monoDigit(size: 11.5, weight: .medium)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        let badge = NSTextField(labelWithString: pane.backend.rawValue)
        badge.font = FmgrTheme.monoDigit(size: 9.5, weight: .semibold)
        badge.textColor = FmgrTheme.secondaryInk
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)
        badge.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(icon); cell.addSubview(label); cell.addSubview(badge)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: badge.leadingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            badge.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
            badge.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}

@MainActor
private final class TerminalPaneTableView: NSTableView {
    var onReturn: (() -> Void)?
    var onEscape: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { onReturn?(); return }
        if event.keyCode == 53 { onEscape?(); return }
        super.keyDown(with: event)
    }
}
