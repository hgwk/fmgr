import AppKit
import FmgrCore

/// Compact transient popover anchored to the RX activity LED showing recent agent/CLI drops.
@MainActor
final class AgentInboxPopoverController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    private let popover = NSPopover()
    private let headerLabel = NSTextField(labelWithString: "Agent Inbox")
    private let countLabel = NSTextField(labelWithString: "")
    private let clearButton = NSButton()
    private let scrollView = NSScrollView()
    private let tableView = AgentInboxTableView()
    private let emptyLabel = NSTextField(labelWithString: "No recent agent activity.")
    private var records: [AgentDropRecord] = []

    var onSelectRecord: ((AgentDropRecord) -> Void)?
    var onClear: (() -> Void)?

    private static let timeFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "HH:mm"
        return fmt
    }()

    override init(nibName nibNameOrNil: NSNib.Name?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 220))
        container.translatesAutoresizingMaskIntoConstraints = false

        headerLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        headerLabel.textColor = .labelColor
        headerLabel.translatesAutoresizingMaskIntoConstraints = false

        countLabel.font = FmgrTheme.monoDigit(size: 10.5)
        countLabel.textColor = FmgrTheme.secondaryInk
        countLabel.translatesAutoresizingMaskIntoConstraints = false

        clearButton.title = "Clear"
        clearButton.isBordered = false
        clearButton.font = .systemFont(ofSize: 11, weight: .medium)
        clearButton.contentTintColor = FmgrTheme.secondaryInk
        clearButton.toolTip = "Clear recent agent drops"
        clearButton.setAccessibilityLabel("Clear agent inbox")
        clearButton.target = self
        clearButton.action = #selector(clearClicked)
        clearButton.translatesAutoresizingMaskIntoConstraints = false

        let divider = FmgrTheme.hairlineView(horizontal: true)

        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        tableView.headerView = nil
        tableView.style = .plain
        tableView.backgroundColor = .clear
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.allowsMultipleSelection = false
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("drop"))
        col.width = 304
        tableView.addTableColumn(col)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked)
        tableView.onReturn = { [weak self] in self?.openSelectedRow() }
        tableView.onEscape = { [weak self] in self?.popover.performClose(nil) }
        tableView.setAccessibilityLabel("Recent agent drops")
        scrollView.documentView = tableView

        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = FmgrTheme.secondaryInk
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        for sub in [headerLabel, countLabel, clearButton, divider, scrollView, emptyLabel] {
            container.addSubview(sub)
        }

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 320),
            container.heightAnchor.constraint(equalToConstant: 268),

            headerLabel.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            headerLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            countLabel.leadingAnchor.constraint(equalTo: headerLabel.trailingAnchor, constant: 6),
            countLabel.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),
            clearButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            clearButton.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),

            divider.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            divider.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 8),

            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
            scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 6),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
        ])
        view = container
    }

    func toggle(relativeTo anchor: NSView, records: [AgentDropRecord]) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        update(records: records)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        view.window?.makeFirstResponder(tableView)
    }

    func update(records: [AgentDropRecord]) {
        self.records = records
        _ = view
        countLabel.stringValue = records.isEmpty ? "" : "\(records.count)"
        clearButton.isHidden = records.isEmpty
        emptyLabel.isHidden = !records.isEmpty
        scrollView.isHidden = records.isEmpty
        tableView.reloadData()
        if !records.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { records.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard records.indices.contains(row) else { return 38 }
        return (records[row].note != nil) ? 54 : 38
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard records.indices.contains(row) else { return nil }
        let record = records[row]
        let cell = AgentDropRowView(record: record, timeText: Self.timeFormatter.string(from: record.timestamp))
        return cell
    }

    @objc private func rowClicked() {
        openSelectedRow()
    }

    private func openSelectedRow() {
        let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
        guard row >= 0, records.indices.contains(row) else { return }
        let record = records[row]
        popover.performClose(nil)
        onSelectRecord?(record)
    }

    @objc private func clearClicked() {
        onClear?()
        update(records: [])
    }
}

@MainActor
private final class AgentDropRowView: NSView {
    private let senderPill = NSView()

    init(record: AgentDropRecord, timeText: String) {
        super.init(frame: .zero)
        wantsLayer = true
        toolTip = record.path

        let titleLabel = NSTextField(labelWithString: record.displayName)
        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let timeLabel = NSTextField(labelWithString: timeText)
        timeLabel.font = FmgrTheme.monoDigit(size: 10)
        timeLabel.textColor = FmgrTheme.secondaryInk
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let topRow = NSStackView(views: [titleLabel])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 6

        if let sender = record.sender, !sender.isEmpty {
            senderPill.wantsLayer = true
            senderPill.layer?.cornerRadius = 4
            let pillLabel = NSTextField(labelWithString: sender)
            pillLabel.font = .systemFont(ofSize: 9.5, weight: .semibold)
            pillLabel.textColor = FmgrTheme.accentText
            pillLabel.lineBreakMode = .byTruncatingTail
            pillLabel.translatesAutoresizingMaskIntoConstraints = false
            senderPill.addSubview(pillLabel)
            senderPill.setContentHuggingPriority(.required, for: .horizontal)
            senderPill.setContentCompressionResistancePriority(.required, for: .horizontal)
            NSLayoutConstraint.activate([
                pillLabel.leadingAnchor.constraint(equalTo: senderPill.leadingAnchor, constant: 5),
                pillLabel.trailingAnchor.constraint(equalTo: senderPill.trailingAnchor, constant: -5),
                pillLabel.topAnchor.constraint(equalTo: senderPill.topAnchor, constant: 1.5),
                pillLabel.bottomAnchor.constraint(equalTo: senderPill.bottomAnchor, constant: -1.5),
                pillLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 88),
            ])
            topRow.addArrangedSubview(senderPill)
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        topRow.addArrangedSubview(spacer)
        topRow.addArrangedSubview(timeLabel)

        let pathLabel = NSTextField(labelWithString: record.compactPath)
        pathLabel.font = FmgrTheme.monoDigit(size: 10)
        pathLabel.textColor = FmgrTheme.secondaryInk
        pathLabel.lineBreakMode = .byTruncatingHead

        let stack = NSStackView(views: [topRow, pathLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false

        if let note = record.note, !note.isEmpty {
            let noteLabel = NSTextField(labelWithString: note)
            noteLabel.font = .systemFont(ofSize: 10.5)
            noteLabel.textColor = .secondaryLabelColor
            noteLabel.lineBreakMode = .byTruncatingTail
            stack.addArrangedSubview(noteLabel)
            noteLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            topRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            pathLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        refreshAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshAppearance()
    }

    private func refreshAppearance() {
        senderPill.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: effectiveAppearance)
    }
}

@MainActor
private final class AgentInboxTableView: NSTableView {
    var onReturn: (() -> Void)?
    var onEscape: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { onReturn?(); return }
        if event.keyCode == 53 { onEscape?(); return }
        super.keyDown(with: event)
    }
}
