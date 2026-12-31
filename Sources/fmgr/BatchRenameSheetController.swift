import AppKit
import FmgrCore

@MainActor
final class BatchRenameSheetController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    enum Mode: Int { case rules, names }

    private let entries: [FileEntry]
    private let existingNamesByParent: [URL: Set<String>]
    private let onApply: ([BatchRenamePreviewRow]) -> Void
    private var rows: [BatchRenamePreviewRow] = []
    private var mode: Mode = .rules
    /// Text last placed in the name list by the sheet itself; any difference is the user's draft.
    private var namesSeed: String?

    let modeSwitch = NSSegmentedControl(labels: ["Rules", "Names"], trackingMode: .selectOne, target: nil, action: nil)
    let rulesView = BatchRenameRulesView()
    let namesView = BatchRenameNamesView()
    private let tableView = NSTableView()
    let summaryLabel = NSTextField(labelWithString: "")
    let renameButton = NSButton(title: "Rename", target: nil, action: nil)
    private var tableTop: [Mode: NSLayoutConstraint] = [:]
    private var selfRetain: BatchRenameSheetController?

    init(entries: [FileEntry], existingNamesByParent: [URL: Set<String>], onApply: @escaping ([BatchRenamePreviewRow]) -> Void) {
        self.entries = entries
        self.existingNamesByParent = existingNamesByParent
        self.onApply = onApply
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 506),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Batch Rename (\(entries.count) items)"
        super.init(window: panel)
        buildUI(in: panel)
        panel.initialFirstResponder = rulesView.findField
        panel.autorecalculatesKeyViewLoop = true
        recomputePreview()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func present(over hostWindow: NSWindow) {
        guard let sheet = window else { return }
        selfRetain = self
        hostWindow.beginSheet(sheet) { [weak self] _ in
            self?.selfRetain = nil
        }
    }

    private func buildUI(in panel: NSWindow) {
        let root = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        panel.contentView = root

        modeSwitch.selectedSegment = Mode.rules.rawValue
        modeSwitch.target = self; modeSwitch.action = #selector(modeChanged)
        modeSwitch.setAccessibilityLabel("Rename mode")
        if BatchRenameNameList.unlistableName(in: entries) != nil {
            modeSwitch.setEnabled(false, forSegment: Mode.names.rawValue)
            modeSwitch.setToolTip("A selected name contains a line break", forSegment: Mode.names.rawValue)
        }
        rulesView.onChange = { [weak self] in self?.recomputePreview() }
        namesView.onChange = { [weak self] in self?.recomputePreview() }
        namesView.onCommit = { [weak self] in self?.renameButton.performClick(nil) }
        namesView.onCancel = { [weak self] in self?.cancelClicked() }
        namesView.isHidden = true

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 22
        tableView.allowsEmptySelection = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.setAccessibilityLabel("Batch rename preview")
        addCol("original", title: "Original", width: 200)
        addCol("proposed", title: "Proposed", width: 215)
        addCol("status", title: "Status", width: 135)
        scroll.documentView = tableView

        summaryLabel.font = .systemFont(ofSize: 11.5)
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.lineBreakMode = .byTruncatingTail

        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelClicked))
        cancelButton.keyEquivalent = "\u{1b}"
        renameButton.target = self; renameButton.action = #selector(renameClicked)
        renameButton.keyEquivalent = "\r"
        renameButton.bezelStyle = .rounded
        let footer = NSStackView(views: [summaryLabel, NSView(), cancelButton, renameButton])
        footer.orientation = .horizontal; footer.alignment = .centerY; footer.spacing = 8

        for sub in [modeSwitch, rulesView, namesView, scroll, footer] {
            sub.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(sub)
        }
        for sub in [rulesView, namesView, scroll, footer] {
            sub.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16).isActive = true
            sub.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16).isActive = true
        }
        let belowRules = scroll.topAnchor.constraint(equalTo: rulesView.bottomAnchor, constant: 12)
        tableTop = [.rules: belowRules, .names: scroll.topAnchor.constraint(equalTo: namesView.bottomAnchor, constant: 10)]
        NSLayoutConstraint.activate([
            modeSwitch.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            modeSwitch.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            rulesView.topAnchor.constraint(equalTo: modeSwitch.bottomAnchor, constant: 12),
            namesView.topAnchor.constraint(equalTo: modeSwitch.bottomAnchor, constant: 12),
            belowRules,
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
        ])
    }

    private func addCol(_ id: String, title: String, width: CGFloat) {
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        col.title = title; col.width = width; col.minWidth = 80
        tableView.addTableColumn(col)
    }

    @objc private func modeChanged() {
        guard let next = Mode(rawValue: modeSwitch.selectedSegment), next != mode else { return }
        if next == .names {
            let names = rows.map(\.proposedName)
            let text = BatchRenameNameList.textOnOpen(draft: namesView.text, seed: namesSeed, names: names)
            if namesSeed == nil || text != namesView.text { namesView.text = text; namesSeed = text }
        }
        mode = next
        rulesView.isHidden = next == .names
        namesView.isHidden = next == .rules
        tableTop.values.forEach { $0.isActive = false }
        tableTop[next]?.isActive = true
        window?.makeFirstResponder(next == .names ? namesView.textView : rulesView.findField)
        recomputePreview()
    }

    private func recomputePreview() {
        let problem: String?
        switch mode {
        case .rules:
            let plan = BatchRenamePlanner.plan(entries: entries, rule: rulesView.rule, existingNamesInParent: existingNamesByParent)
            rows = plan.rows
            let errors = rows.filter { $0.error != nil }.count
            if let regexError = plan.regexError {
                problem = "Invalid regex: \(regexError)"
            } else {
                problem = errors > 0 ? "\(errors) conflict\(errors == 1 ? "" : "s") — resolve before renaming" : nil
            }
        case .names:
            let list = BatchRenameNameList.parse(text: namesView.text, entries: entries, existingNamesInParent: existingNamesByParent)
            rows = list.rows
            problem = list.message
        }
        tableView.reloadData()

        let changed = rows.filter(\.isChanged).count
        summaryLabel.stringValue = problem ?? "\(changed) of \(rows.count) items will be renamed"
        summaryLabel.textColor = problem == nil ? .secondaryLabelColor : .systemOrange
        renameButton.isEnabled = problem == nil && changed > 0
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row), let id = tableColumn?.identifier.rawValue else { return nil }
        let item = rows[row]
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 11.5)
        label.lineBreakMode = .byTruncatingMiddle
        switch id {
        case "original":
            label.stringValue = item.originalName
            label.textColor = .secondaryLabelColor
        case "proposed":
            label.stringValue = item.proposedName
            label.textColor = item.error != nil ? .systemOrange : (item.isChanged ? .labelColor : .secondaryLabelColor)
        default:
            label.stringValue = item.error ?? (item.isChanged ? "Rename" : "Unchanged")
            label.toolTip = item.error
            label.textColor = item.error != nil ? .systemOrange : (item.isChanged ? FmgrTheme.accentText : .secondaryLabelColor)
        }
        return label
    }

    @objc private func cancelClicked() {
        guard let sheet = window else { return }
        sheet.sheetParent?.endSheet(sheet, returnCode: .cancel)
    }

    @objc private func renameClicked() {
        guard let sheet = window else { return }
        recomputePreview()
        guard renameButton.isEnabled else { return }
        let snapshot = rows
        sheet.sheetParent?.endSheet(sheet, returnCode: .OK)
        onApply(snapshot)
    }
}

extension PaneViewController {
    func presentBatchRename(for entries: [FileEntry]) {
        guard let hostWindow = view.window else { return }
        var existing: [URL: Set<String>] = [:]
        let engine = LocalFileSystemEngine()
        for entry in entries {
            let parent = entry.url.deletingLastPathComponent()
            if existing[parent] == nil {
                let names = (try? engine.contents(of: parent, includeHidden: true).map(\.name)) ?? []
                existing[parent] = Set(names)
            }
        }
        let sheet = BatchRenameSheetController(entries: entries, existingNamesByParent: existing) { [weak self] rows in
            FileTransferCenter.shared.runUncancellable {
                Result { try BatchRenamePlanner.apply(rows: rows) }
            } onFinish: { [weak self] result in
                switch result {
                case let .success(records):
                    guard let self else { return }
                    if !records.isEmpty { self.onRecordUndo?(.move(items: records)) }
                    self.reloadCurrentDirectory(force: true)
                    self.showTransientStatus("Renamed \(records.count) \(records.count == 1 ? "item" : "items")")
                case let .failure(error):
                    self?.reloadCurrentDirectory(force: true)
                    FileActionPrompts.showError(title: "Batch Rename Failed", message: error.localizedDescription)
                }
            }
        }
        sheet.present(over: hostWindow)
    }
}
