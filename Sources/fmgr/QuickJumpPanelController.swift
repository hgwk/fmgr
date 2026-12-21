import AppKit
import FmgrCore

@MainActor
final class QuickJumpPanelController: NSWindowController, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    enum OpenDestination {
        case activeTab
        case newTab
        case otherPane
    }

    private let session: SessionController
    private let effectView = NSVisualEffectView()
    private let searchWell = NSView()
    private let searchField = NSTextField()
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private let hintLabel = NSTextField(labelWithString: "↩ Open   ⌘↩ New Tab   ⌥↩ Other Pane   Esc Close")
    private var candidates: [JumpCandidate] = []
    private var onSelect: ((String, OpenDestination) -> Void)?

    init(session: SessionController) {
        self.session = session
        let panel = QuickJumpPanel(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 390),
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
        panel.onReturnShortcut = { [weak self] dest in
            self?.commitSelection(destination: dest)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func present(relativeTo parent: NSWindow?, initialQuery: String, onSelect: @escaping (String, OpenDestination) -> Void) {
        self.onSelect = onSelect
        FmgrTheme.applyHairlineBorder(effectView.layer, cornerRadius: 10, color: FmgrTheme.hairlineStrong, borderWidth: 0.5, appearance: effectView.effectiveAppearance)
        FmgrTheme.applyRecessedWell(searchWell.layer, cornerRadius: 7, borderWidth: 0.5, appearance: effectView.effectiveAppearance)
        searchField.stringValue = initialQuery
        refreshResults(query: initialQuery)

        if let panel = window, let parent {
            let parentFrame = parent.frame
            let x = parentFrame.midX - panel.frame.width / 2
            let y = parentFrame.maxY - panel.frame.height - 84
            panel.setFrameOrigin(NSPoint(x: x, y: max(parentFrame.minY + 40, y)))
        }
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(searchField)
        if !initialQuery.isEmpty, let editor = searchField.currentEditor() {
            editor.selectedRange = NSRange(location: (initialQuery as NSString).length, length: 0)
        }
    }

    func dismiss() {
        window?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        dismiss()
    }

    func controlTextDidChange(_ obj: Notification) {
        refreshResults(query: searchField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss()
            return true
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(delta: 1)
            return true
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(delta: -1)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            let mods = NSApp.currentEvent?.modifierFlags ?? []
            let dest: OpenDestination
            if mods.contains(.command) {
                dest = .newTab
            } else if mods.contains(.option) {
                dest = .otherPane
            } else {
                dest = .activeTab
            }
            commitSelection(destination: dest)
            return true
        default:
            return false
        }
    }

    private func moveSelection(delta: Int) {
        guard !candidates.isEmpty else { return }
        let current = tableView.selectedRow
        let next = min(max(0, (current < 0 ? 0 : current) + delta), candidates.count - 1)
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    private func commitSelection(destination: OpenDestination) {
        let row = tableView.selectedRow
        let chosenPath: String?
        if candidates.indices.contains(row) {
            chosenPath = candidates[row].path
        } else {
            let trimmed = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            chosenPath = (trimmed.hasPrefix("/") || trimmed.hasPrefix("~"))
                ? DirectoryHistory.normalize(trimmed)
                : nil
        }
        guard let path = chosenPath else { return }
        let callback = onSelect
        dismiss()
        callback?(path, destination)
    }

    private func refreshResults(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var results = session.jumpCandidates(query: trimmed, limit: 25)

        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            let direct = QuickJumpPathCompletion.candidates(for: trimmed)
            let directPaths = Set(direct.map(\.path))
            results = direct + results.filter { !directPaths.contains($0.path) }
        }

        candidates = results
        tableView.reloadData()
        if !candidates.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { candidates.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard candidates.indices.contains(row) else { return nil }
        let id = NSUserInterfaceItemIdentifier("jumpRow")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? QuickJumpRowView)
            ?? QuickJumpRowView(identifier: id)
        cell.configure(candidate: candidates[row])
        return cell
    }

    private func setupUI(in panel: NSPanel) {
        let effect = effectView
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.masksToBounds = true
        FmgrTheme.applyHairlineBorder(effect.layer, cornerRadius: 10, color: FmgrTheme.hairlineStrong, borderWidth: 0.5, appearance: effect.effectiveAppearance)

        searchWell.wantsLayer = true
        searchWell.translatesAutoresizingMaskIntoConstraints = false
        FmgrTheme.applyRecessedWell(searchWell.layer, cornerRadius: 7, borderWidth: 0.5, appearance: effect.effectiveAppearance)

        searchField.placeholderString = "Jump to folder or type /path…"
        searchField.font = .systemFont(ofSize: 15, weight: .regular)
        searchField.isBordered = false
        searchField.focusRingType = .none
        searchField.drawsBackground = false
        searchField.delegate = self
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchWell.addSubview(searchField)

        let topSep = FmgrTheme.hairlineView(horizontal: true)

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("jump"))
        col.width = 600
        tableView.addTableColumn(col)
        tableView.headerView = nil
        tableView.rowHeight = 40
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
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let bottomSep = FmgrTheme.hairlineView(horizontal: true)

        hintLabel.font = FmgrTheme.monoDigit(size: 10.5)
        hintLabel.textColor = FmgrTheme.secondaryInk
        hintLabel.alignment = .center
        hintLabel.translatesAutoresizingMaskIntoConstraints = false

        for sub in [searchWell, topSep, scrollView, bottomSep, hintLabel] {
            effect.addSubview(sub)
        }
        NSLayoutConstraint.activate([
            searchWell.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 12),
            searchWell.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -12),
            searchWell.topAnchor.constraint(equalTo: effect.topAnchor, constant: 12),
            searchWell.heightAnchor.constraint(equalToConstant: 34),

            searchField.leadingAnchor.constraint(equalTo: searchWell.leadingAnchor, constant: 10),
            searchField.trailingAnchor.constraint(equalTo: searchWell.trailingAnchor, constant: -10),
            searchField.centerYAnchor.constraint(equalTo: searchWell.centerYAnchor),

            topSep.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            topSep.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            topSep.topAnchor.constraint(equalTo: searchWell.bottomAnchor, constant: 10),

            scrollView.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topSep.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomSep.topAnchor),

            bottomSep.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            bottomSep.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            bottomSep.bottomAnchor.constraint(equalTo: hintLabel.topAnchor, constant: -6),

            hintLabel.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 12),
            hintLabel.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -12),
            hintLabel.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -7),
        ])
        panel.contentView = effect
    }

    @objc private func rowDoubleClicked() {
        commitSelection(destination: .activeTab)
    }
}

private final class QuickJumpPanel: NSPanel {
    var onReturnShortcut: ((QuickJumpPanelController.OpenDestination) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 36 || event.keyCode == 76 {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command {
                onReturnShortcut?(.newTab)
                return true
            }
            if flags == .option {
                onReturnShortcut?(.otherPane)
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}
