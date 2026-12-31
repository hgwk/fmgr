import AppKit
import FmgrCore

extension PaneViewController {
    func canExtractArchive(_ explicit: [FileEntry]? = nil) -> Bool {
        let targets = explicit ?? selectedEntries()
        guard targets.count == 1, let entry = targets.first else { return false }
        return !entry.isTraversableDirectory && ArchiveService.canExtract(entry.url)
    }

    func compressItems(_ explicit: [FileEntry]? = nil) {
        let sources = (explicit ?? selectedEntries()).map(\.url)
        guard let folder = sharedParent(of: sources) else { return }
        // Column View opens a selected folder, and the new zip appears beside it.
        let isColumn = session.activeTab(in: side)?.viewMode == .column
        runArchiveWork("Compressing…", failureTitle: "Compress Failed", undoKind: .createZip, folder: folder, leaving: isColumn ? sources : []) {
            try ArchiveService.compress(items: sources, in: folder)
        }
    }

    func extractArchive(_ explicit: [FileEntry]? = nil) {
        guard canExtractArchive(explicit), let archive = (explicit ?? selectedEntries()).first?.url else { return }
        let folder = archive.deletingLastPathComponent()
        runArchiveWork("Extracting \(archive.lastPathComponent)…", failureTitle: "Extract Failed", undoKind: .extract, folder: folder) {
            try ArchiveService.extract(archive: archive, in: folder)
        }
    }

    private func runArchiveWork(
        _ status: String,
        failureTitle: String,
        undoKind: CreatedItemKind,
        folder: URL,
        leaving: [URL] = [],
        _ work: @escaping @Sendable () throws -> URL
    ) {
        showTransientStatus(status, autoClear: false)
        FileTransferCenter.shared.runUncancellable {
            Result { try work() }
        } onFinish: { [weak self] result in
            switch result {
            case let .success(url):
                guard let self else { return }
                self.onRecordUndo?(.create(kind: undoKind, items: [url]))
                self.showNewItems([url], in: folder, leaving: leaving)
                self.showTransientStatus("Created \(url.lastPathComponent)")
            case let .failure(error):
                self?.showTransientStatus(failureTitle)
                FileActionPrompts.showError(title: failureTitle, message: error.localizedDescription)
            }
        }
    }
}

extension MainWindowController {
    @objc func compressAction(_ sender: Any?) {
        guard canActOnSelection() else { return }
        dualPaneVC.activePaneVC.compressItems()
    }

    @objc func extractHereAction(_ sender: Any?) {
        guard canActOnSelection() else { return }
        dualPaneVC.activePaneVC.extractArchive()
    }
}
