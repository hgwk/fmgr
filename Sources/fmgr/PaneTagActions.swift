import AppKit
import FmgrCore

extension PaneViewController {
    func setTag(_ color: FinderTagColor, on isOn: Bool, for targets: [FileEntry]) {
        editTags(of: targets, verb: isOn ? "Tagged" : "Untagged") { FinderTags.setting(color, on: isOn, in: $0) }
    }

    func clearTags(of targets: [FileEntry]) {
        editTags(of: targets, verb: "Cleared tags from") { _ in [] }
    }

    private func editTags(
        of targets: [FileEntry],
        verb: String,
        _ transform: @escaping @Sendable ([FinderTag]) -> [FinderTag]
    ) {
        let urls = targets.map(\.url)
        guard !urls.isEmpty else { return }
        FileTransferCenter.shared.runUncancellable {
            FinderTagChange.edit(urls, transform)
        } onFinish: { [weak self] outcome in
            let count = outcome.changes.count
            if count > 0 {
                self?.onRecordUndo?(.setTags(changes: outcome.changes))
                self?.onFilesChanged?()
                self?.showTransientStatus("\(verb) \(count) \(count == 1 ? "item" : "items")")
            }
            if let error = outcome.error {
                FileActionPrompts.showError(title: "Some Tags Were Not Changed", message: error.localizedDescription)
            }
        }
    }
}

extension MainWindowController {
    @objc func toggleFinderTagAction(_ sender: NSMenuItem) {
        guard canActOnSelection(), let color = FinderTagColor(rawValue: sender.tag) else { return }
        let pane = dualPaneVC.activePaneVC, targets = pane.selectedEntries()
        pane.setTag(color, on: FinderTags.state(of: color, in: targets.map(\.tags)) != .on, for: targets)
    }

    @objc func clearFinderTagsAction(_ sender: Any?) {
        guard canActOnSelection() else { return }
        dualPaneVC.activePaneVC.clearTags(of: dualPaneVC.activePaneVC.selectedEntries())
    }

    func validateFinderTagItem(_ menuItem: NSMenuItem) -> Bool {
        let isEnabled = canActOnSelection()
        let tagLists = isEnabled ? dualPaneVC.activePaneVC.selectedEntries().map(\.tags) : []
        guard let color = FinderTagColor(rawValue: menuItem.tag) else { return tagLists.contains { !$0.isEmpty } }
        menuItem.state = FinderTagMenuBuilder.controlState(for: FinderTags.state(of: color, in: tagLists))
        return isEnabled
    }
}
