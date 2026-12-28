import AppKit
import FmgrCore

extension PaneViewController {
    func buildLayout() {
        view.wantsLayer = true

        cardView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cardView)
        cardTopConstraint = cardView.topAnchor.constraint(equalTo: view.topAnchor)
        cardBottomConstraint = cardView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            cardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            cardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            cardTopConstraint,
            cardBottomConstraint,
        ])

        miniHeader.wantsLayer = true
        miniHeader.isHidden = true
        miniHeader.translatesAutoresizingMaskIntoConstraints = false
        miniHeaderHeightConstraint = miniHeader.heightAnchor.constraint(equalToConstant: 0)

        topAccent.wantsLayer = true
        topAccent.translatesAutoresizingMaskIntoConstraints = false
        miniIcon.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        miniIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
        miniIcon.translatesAutoresizingMaskIntoConstraints = false

        miniTitleLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        miniTitleLabel.lineBreakMode = .byTruncatingMiddle
        miniTitleLabel.translatesAutoresizingMaskIntoConstraints = false

        miniCountLabel.font = FmgrTheme.monoDigit(size: 10)
        miniCountLabel.textColor = FmgrTheme.secondaryInk
        miniCountLabel.translatesAutoresizingMaskIntoConstraints = false

        closeSplitButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close Split Pane")
        closeSplitButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        closeSplitButton.isBordered = false
        closeSplitButton.contentTintColor = FmgrTheme.secondaryInk
        closeSplitButton.target = self
        closeSplitButton.action = #selector(closeSplitClicked)
        closeSplitButton.toolTip = "Close Split Pane (⌘\\)"
        closeSplitButton.translatesAutoresizingMaskIntoConstraints = false

        miniHeader.addSubview(topAccent)
        miniHeader.addSubview(miniIcon)
        miniHeader.addSubview(miniTitleLabel)
        miniHeader.addSubview(miniCountLabel)
        miniHeader.addSubview(closeSplitButton)

        miniHeaderSeparator.isHidden = true
        findBar.isHidden = true
        findBarHeightConstraint = findBar.heightAnchor.constraint(equalToConstant: 0)
        contentHost.translatesAutoresizingMaskIntoConstraints = false

        let statusSeparator = FmgrTheme.hairlineView(horizontal: true)
        let statusBar = ChassisBarView()
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = FmgrTheme.monoDigit(size: 11)
        statusLabel.textColor = FmgrTheme.secondaryInk
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        pathLabel.font = FmgrTheme.monoDigit(size: 10.5)
        pathLabel.textColor = FmgrTheme.secondaryInk
        pathLabel.lineBreakMode = .byTruncatingHead
        pathLabel.alignment = .right
        pathLabel.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(statusLabel); statusBar.addSubview(pathLabel); statusBar.addSubview(activityLED)
        statusLeadingConstraint = statusLabel.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 9)
        activityLEDTrailingConstraint = activityLED.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -10)

        for sub in [miniHeader, miniHeaderSeparator, findBar, contentHost, statusSeparator, statusBar] {
            cardView.addSubview(sub)
        }

        NSLayoutConstraint.activate([
            miniHeader.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            miniHeader.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            miniHeader.topAnchor.constraint(equalTo: cardView.topAnchor),
            miniHeaderHeightConstraint,

            topAccent.leadingAnchor.constraint(equalTo: miniHeader.leadingAnchor, constant: 8),
            topAccent.trailingAnchor.constraint(equalTo: miniHeader.trailingAnchor, constant: -8),
            topAccent.bottomAnchor.constraint(equalTo: miniHeader.bottomAnchor),
            topAccent.heightAnchor.constraint(equalToConstant: 20),

            miniIcon.leadingAnchor.constraint(equalTo: miniHeader.leadingAnchor, constant: 10),
            miniIcon.centerYAnchor.constraint(equalTo: miniHeader.centerYAnchor),
            miniIcon.widthAnchor.constraint(equalToConstant: 14),
            miniTitleLabel.leadingAnchor.constraint(equalTo: miniIcon.trailingAnchor, constant: 5),
            miniTitleLabel.centerYAnchor.constraint(equalTo: miniHeader.centerYAnchor),
            miniTitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: miniCountLabel.leadingAnchor, constant: -6),
            miniCountLabel.trailingAnchor.constraint(equalTo: closeSplitButton.leadingAnchor, constant: -6),
            miniCountLabel.centerYAnchor.constraint(equalTo: miniHeader.centerYAnchor),
            closeSplitButton.trailingAnchor.constraint(equalTo: miniHeader.trailingAnchor, constant: -8),
            closeSplitButton.centerYAnchor.constraint(equalTo: miniHeader.centerYAnchor),
            closeSplitButton.widthAnchor.constraint(equalToConstant: 16),
            closeSplitButton.heightAnchor.constraint(equalToConstant: 16),

            miniHeaderSeparator.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            miniHeaderSeparator.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            miniHeaderSeparator.topAnchor.constraint(equalTo: miniHeader.bottomAnchor),

            findBar.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            findBar.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            findBar.topAnchor.constraint(equalTo: miniHeaderSeparator.bottomAnchor),
            findBarHeightConstraint,

            contentHost.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            contentHost.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            contentHost.topAnchor.constraint(equalTo: findBar.bottomAnchor),
            contentHost.bottomAnchor.constraint(equalTo: statusSeparator.topAnchor),

            statusSeparator.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            statusSeparator.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            statusSeparator.bottomAnchor.constraint(equalTo: statusBar.topAnchor),

            statusBar.leadingAnchor.constraint(equalTo: cardView.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: cardView.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: cardView.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 22),

            statusLeadingConstraint,
            statusLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: pathLabel.leadingAnchor, constant: -10),
            pathLabel.trailingAnchor.constraint(equalTo: activityLED.leadingAnchor, constant: -8),
            pathLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            pathLabel.widthAnchor.constraint(lessThanOrEqualTo: statusBar.widthAnchor, multiplier: 0.45),
            activityLEDTrailingConstraint,
            activityLED.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
        ])
    }

    func applySplitCardAppearance(splitActive: Bool, isActivePane: Bool) {
        cardTopConstraint.constant = splitActive ? 8 : 0
        cardBottomConstraint.constant = splitActive ? -8 : 0
        statusLeadingConstraint.constant = splitActive ? 12 : 9
        activityLEDTrailingConstraint.constant = splitActive ? -12 : -10
        contentHost.alphaValue = (splitActive && !isActivePane) ? 0.84 : 1.0
        cardView.setSplitAppearance(splitEnabled: splitActive, isActive: isActivePane)
    }

    @objc private func closeSplitClicked() { onCloseSplit?() }

    func createNewFolder() {
        guard let currentPath = session.activeTab(in: side)?.currentPath else { return }
        guard let name = FileActionPrompts.promptForText(window: view.window, title: "New Folder", message: "Enter a name for the new folder in \(DirectoryHistory.displayTitle(for: currentPath)).", initialValue: "Untitled Folder", confirmTitle: "Create") else { return }
        do {
            let url = try LocalFileSystemEngine().createFolder(named: name, in: URL(fileURLWithPath: currentPath))
            onRecordUndo?(.create(kind: .createFolder, items: [url])); session.setSelectedPath(url.path, in: side)
            reloadCurrentDirectory(force: true)
        } catch { FileActionPrompts.showError(message: error.localizedDescription) }
    }

    func renameSelected() {
        let selected = selectedEntries()
        if selected.count > 1 { presentBatchRename(for: selected); return }
        guard let item = selected.first else { return }
        guard let newName = FileActionPrompts.promptForText(window: view.window, title: "Rename", message: "Enter a new name for \"\(item.name)\".", initialValue: item.name, confirmTitle: "Rename", selectStemOnly: !item.isTraversableDirectory) else { return }
        guard newName != item.name else { return }
        do {
            let renamed = try LocalFileSystemEngine().renameItem(at: item.url, to: newName)
            onRecordUndo?(.rename(from: item.url, to: renamed)); session.setSelectedPath(renamed.path, in: side)
            reloadCurrentDirectory(force: true)
        } catch { FileActionPrompts.showError(message: error.localizedDescription) }
    }

    func trashSelected() {
        let selected = selectedEntries()
        guard !selected.isEmpty else { return }
        do {
            let recs = try FileOperations.trashItemsWithRecords(selected.map(\.url))
            if !recs.isEmpty { onRecordUndo?(.trash(items: recs)) }; session.setSelectedPath(nil, in: side)
            reloadCurrentDirectory(force: true)
        } catch { FileActionPrompts.showError(message: error.localizedDescription) }
    }

    func copyCurrentOrSelectedPaths(_ explicit: [FileEntry]? = nil) {
        let targets = explicit ?? selectedEntries()
        let paths = !targets.isEmpty ? targets.map(\.path) : (session.activeTab(in: side).map { [$0.currentPath] } ?? [])
        guard !paths.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    func openInTerminal(_ explicit: [FileEntry]? = nil) {
        let targets = explicit ?? selectedEntries()
        let folderURL: URL
        if let first = targets.first { folderURL = first.isTraversableDirectory ? first.url : first.url.deletingLastPathComponent() }
        else if let current = session.activeTab(in: side)?.currentPath { folderURL = URL(fileURLWithPath: current) }
        else { return }
        NSWorkspace.shared.open([folderURL], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"), configuration: NSWorkspace.OpenConfiguration())
    }

    func revealInFinder(_ explicit: [FileEntry]? = nil) {
        let targets = explicit ?? selectedEntries()
        let urls = targets.isEmpty ? selectedURLsOrCurrentDirectory() : targets.map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }
}
