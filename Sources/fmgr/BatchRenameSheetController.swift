import AppKit
import FmgrCore

@MainActor
final class BatchRenameSheetController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private let entries: [FileEntry]
    private let existingNamesByParent: [URL: Set<String>]
    private let onApply: ([BatchRenamePreviewRow]) -> Void
    private var rows: [BatchRenamePreviewRow] = []

    private let findField = NSTextField()
    private let replaceField = NSTextField()
    private let regexCheck = NSButton(checkboxWithTitle: "Regex", target: nil, action: nil)
    private let prefixField = NSTextField()
    private let suffixField = NSTextField()
    private let seqCheck = NSButton(checkboxWithTitle: "Sequence", target: nil, action: nil)
    private let seqStartField = NSTextField(string: "1")
    private let seqPadField = NSTextField(string: "2")
    private let seqPrefixField = NSTextField(string: "_")
    private let bumpCheck = NSButton(checkboxWithTitle: "Bump version (_v01 → _v02)", target: nil, action: nil)
    private let dateCheck = NSButton(checkboxWithTitle: "Prepend date (YYYYMMDD_)", target: nil, action: nil)
    private let tableView = NSTableView()
    private let summaryLabel = NSTextField(labelWithString: "")
    private let renameButton = NSButton(title: "Rename", target: nil, action: nil)
    private var selfRetain: BatchRenameSheetController?

    init(entries: [FileEntry], existingNamesByParent: [URL: Set<String>], onApply: @escaping ([BatchRenamePreviewRow]) -> Void) {
        self.entries = entries
        self.existingNamesByParent = existingNamesByParent
        self.onApply = onApply
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Batch Rename (\(entries.count) items)"
        super.init(window: panel)
        buildUI(in: panel)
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

        findField.placeholderString = "Find"
        replaceField.placeholderString = "Replace"
        prefixField.placeholderString = "Prefix"
        suffixField.placeholderString = "Suffix (before ext)"
        seqStartField.alignment = .right; seqPadField.alignment = .right
        for field in [findField, replaceField, prefixField, suffixField, seqStartField, seqPadField, seqPrefixField] {
            field.delegate = self
            field.font = .systemFont(ofSize: 12)
        }
        for field in [findField, replaceField, prefixField, suffixField] {
            field.setContentHuggingPriority(.defaultLow, for: .horizontal)
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        findField.setAccessibilityLabel("Find text"); replaceField.setAccessibilityLabel("Replace text")
        prefixField.setAccessibilityLabel("Filename prefix"); suffixField.setAccessibilityLabel("Filename suffix")
        seqStartField.setAccessibilityLabel("Sequence start number"); seqPadField.setAccessibilityLabel("Sequence digit padding")
        seqPrefixField.setAccessibilityLabel("Sequence separator"); tableView.setAccessibilityLabel("Batch rename preview")
        for check in [regexCheck, seqCheck, bumpCheck, dateCheck] {
            check.target = self; check.action = #selector(controlChanged)
            check.font = .systemFont(ofSize: 12)
            check.setContentHuggingPriority(.required, for: .horizontal)
            check.setContentCompressionResistancePriority(.required, for: .horizontal)
        }

        let row1 = hStack([labeled("Find", findField), labeled("Replace", replaceField), regexCheck], spacing: 10)
        let row2 = hStack([labeled("Prefix", prefixField), labeled("Suffix", suffixField)], spacing: 10)
        seqStartField.widthAnchor.constraint(equalToConstant: 44).isActive = true
        seqPadField.widthAnchor.constraint(equalToConstant: 36).isActive = true
        seqPrefixField.widthAnchor.constraint(equalToConstant: 36).isActive = true
        for field in [seqStartField, seqPadField, seqPrefixField] {
            field.setContentHuggingPriority(.required, for: .horizontal)
            field.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        let row3 = hStack([seqCheck, labeled("Start", seqStartField), labeled("Pad", seqPadField), labeled("Sep", seqPrefixField)], spacing: 10)
        let row4 = hStack([bumpCheck, dateCheck], spacing: 18)

        let formStack = NSStackView(views: [row1, row2, row3, row4])
        formStack.orientation = .vertical
        formStack.alignment = .leading
        formStack.spacing = 9
        formStack.translatesAutoresizingMaskIntoConstraints = false

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.rowHeight = 22
        tableView.allowsEmptySelection = true
        tableView.dataSource = self
        tableView.delegate = self
        addCol("original", title: "Original", width: 220)
        addCol("proposed", title: "Proposed", width: 250)
        addCol("status", title: "Status", width: 130)
        scroll.documentView = tableView

        summaryLabel.font = .systemFont(ofSize: 11.5)
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.lineBreakMode = .byTruncatingTail
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false

        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelClicked))
        cancelButton.keyEquivalent = "\u{1b}"
        renameButton.target = self; renameButton.action = #selector(renameClicked)
        renameButton.keyEquivalent = "\r"
        renameButton.bezelStyle = .rounded
        let footer = hStack([summaryLabel, NSView(), cancelButton, renameButton], spacing: 8)
        footer.translatesAutoresizingMaskIntoConstraints = false

        for sub in [formStack, scroll, footer] { root.addSubview(sub) }
        NSLayoutConstraint.activate([
            formStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            formStack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            formStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            row1.widthAnchor.constraint(equalTo: formStack.widthAnchor),
            row2.widthAnchor.constraint(equalTo: formStack.widthAnchor),
            findField.widthAnchor.constraint(equalTo: replaceField.widthAnchor),
            prefixField.widthAnchor.constraint(equalTo: suffixField.widthAnchor),

            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: formStack.bottomAnchor, constant: 12),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),

            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
        ])
    }

    private func addCol(_ id: String, title: String, width: CGFloat) {
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        col.title = title; col.width = width; col.minWidth = 80
        tableView.addTableColumn(col)
    }

    private func labeled(_ title: String, _ field: NSTextField) -> NSStackView {
        let lbl = NSTextField(labelWithString: title)
        lbl.font = .systemFont(ofSize: 11.5, weight: .medium)
        lbl.textColor = .secondaryLabelColor
        lbl.setContentHuggingPriority(.required, for: .horizontal)
        lbl.setContentCompressionResistancePriority(.required, for: .horizontal)
        let s = NSStackView(views: [lbl, field])
        s.orientation = .horizontal; s.alignment = .centerY; s.spacing = 6
        return s
    }

    private func hStack(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .horizontal; s.alignment = .centerY; s.spacing = spacing
        return s
    }

    func controlTextDidChange(_ obj: Notification) { recomputePreview() }
    @objc private func controlChanged() { recomputePreview() }

    private func recomputePreview() {
        let rule = BatchRenameRule(
            find: findField.stringValue,
            replace: replaceField.stringValue,
            useRegex: regexCheck.state == .on,
            prefix: prefixField.stringValue,
            suffix: suffixField.stringValue,
            sequenceEnabled: seqCheck.state == .on,
            sequenceStart: Int(seqStartField.stringValue) ?? 1,
            sequencePadding: max(1, Int(seqPadField.stringValue) ?? 2),
            sequencePrefix: seqPrefixField.stringValue,
            bumpVersion: bumpCheck.state == .on,
            prependDate: dateCheck.state == .on
        )
        let plan = BatchRenamePlanner.plan(entries: entries, rule: rule, existingNamesInParent: existingNamesByParent)
        rows = plan.rows
        tableView.reloadData()

        let changed = rows.filter(\.isChanged).count
        let errors = rows.filter { $0.error != nil }.count
        if let regexError = plan.regexError {
            summaryLabel.stringValue = "Invalid regex: \(regexError)"
            summaryLabel.textColor = .systemOrange
            renameButton.isEnabled = false
        } else if errors > 0 {
            summaryLabel.stringValue = "\(errors) conflict\(errors == 1 ? "" : "s") — resolve before renaming"
            summaryLabel.textColor = .systemOrange
            renameButton.isEnabled = false
        } else {
            summaryLabel.stringValue = "\(changed) of \(rows.count) items will be renamed"
            summaryLabel.textColor = .secondaryLabelColor
            renameButton.isEnabled = changed > 0
        }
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
