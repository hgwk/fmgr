import AppKit
import FmgrCore

extension SidebarViewController {
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard rows.indices.contains(row) else { return nil }
        switch rows[row] {
        case let .bookmark(path, _, _, _, _, _, _, _, _):
            let item = NSPasteboardItem()
            item.setString(path, forType: Self.bookmarkDragType)
            return item
        case let .download(_, path, _):
            return URL(fileURLWithPath: path) as NSURL
        default:
            return nil
        }
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: any NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        let groups = session.activeWorkspace.groupedBookmarks()
        if let draggedPath = info.draggingPasteboard.string(forType: Self.bookmarkDragType) {
            guard session.activeWorkspace.pinnedFolders.contains(draggedPath),
                  let dest = SidebarSectionModel.bookmarkDropDestination(
                      row: row, dropOperation: dropOperation, in: rows, groups: groups, preferAboveLine: true
                  ) else { return [] }
            tableView.setDropRow(dest.highlightRow, dropOperation: dest.highlightOperation)
            return .move
        }
        if let dest = SidebarSectionModel.bookmarkDropDestination(
            row: row, dropOperation: dropOperation, in: rows, groups: groups, preferAboveLine: false
        ) {
            let dirs = droppedDirectoryURLs(from: info)
            guard !dirs.isEmpty else { return [] }
            tableView.setDropRow(dest.highlightRow, dropOperation: dest.highlightOperation)
            return .link
        }
        guard let destURL = dropFolderURL(forRow: row),
              let proposal = FileDropHandler.validate(info: info, destinationURL: destURL) else {
            return []
        }
        tableView.setDropRow(row, dropOperation: .on)
        return proposal.operation
    }

    func tableView(
        _ tableView: NSTableView,
        acceptDrop info: any NSDraggingInfo,
        row: Int,
        dropOperation: NSTableView.DropOperation
    ) -> Bool {
        let groups = session.activeWorkspace.groupedBookmarks()
        if let draggedPath = info.draggingPasteboard.string(forType: Self.bookmarkDragType) {
            guard let dest = SidebarSectionModel.bookmarkDropDestination(
                row: row, dropOperation: dropOperation, in: rows, groups: groups, preferAboveLine: true
            ) else { return false }
            session.moveBookmark(path: draggedPath, toSection: dest.section, atIndex: dest.indexInSection)
            return true
        }
        if let dest = SidebarSectionModel.bookmarkDropDestination(
            row: row, dropOperation: dropOperation, in: rows, groups: groups, preferAboveLine: false
        ) {
            let dirs = droppedDirectoryURLs(from: info)
            guard !dirs.isEmpty else { return false }
            let added = session.addPinnedFolders(dirs.map(\.path), at: dest.indexInSection, toSection: dest.section)
            onBookmarksAdded?(added)
            return true
        }
        guard let destURL = dropFolderURL(forRow: row),
              let proposal = FileDropHandler.validate(info: info, destinationURL: destURL) else {
            return false
        }
        onDropFilesToFolder?(proposal.sources, proposal.destination, proposal.action)
        return true
    }

    private func droppedDirectoryURLs(from info: any NSDraggingInfo) -> [URL] {
        let engine = LocalFileSystemEngine()
        return FileDropHandler.readFileURLs(from: info).filter { engine.directoryExists(at: $0) }
    }

    private func dropFolderURL(forRow row: Int) -> URL? {
        guard rows.indices.contains(row), case let .recent(path) = rows[row] else { return nil }
        return URL(fileURLWithPath: path)
    }

    func menuForRow(_ row: Int) -> NSMenu? {
        guard rows.indices.contains(row) else { return nil }
        switch rows[row] {
        case .bookmarksHeader:
            let menu = NSMenu()
            menu.addItem(MenuActionItem(title: "New Section…", symbol: "rectangle.stack.badge.plus") { [weak self] in self?.onCreateBookmarkSection?() })
            let nestItem = MenuActionItem(title: "Auto-Nest Subfolders", symbol: "list.bullet.indent") { [weak self] in self?.session.toggleAutoNestBookmarks() }
            nestItem.state = session.autoNestBookmarksEnabled ? .on : .off
            menu.addItem(nestItem)
            return menu
        case let .sectionHeader(title):
            let menu = NSMenu()
            menu.addItem(MenuActionItem(title: "Rename Section…", symbol: "pencil") { [weak self] in self?.onRenameBookmarkSection?(title) })
            menu.addItem(MenuActionItem(title: "Delete Section (keep bookmarks)", symbol: "trash") { [weak self] in self?.onDeleteBookmarkSection?(title) })
            menu.addItem(.separator())
            let nestItem = MenuActionItem(title: "Auto-Nest Subfolders", symbol: "list.bullet.indent") { [weak self] in self?.session.toggleAutoNestBookmarks() }
            nestItem.state = session.autoNestBookmarksEnabled ? .on : .off
            menu.addItem(nestItem)
            return menu
        case let .bookmark(path, _, _, _, _, _, _, _, _):
            let menu = NSMenu()
            menu.addItem(MenuActionItem(title: "Open in New Tab", symbol: "plus.square.on.square") { [weak self] in self?.onOpenFolderNewTab?(path) })
            menu.addItem(MenuActionItem(title: "Open in Other Pane", symbol: "rectangle.split.2x1") { [weak self] in self?.onOpenFolderOtherPane?(path) })
            menu.addItem(.separator())
            menu.addItem(MenuActionItem(title: "Rename Label…", symbol: "pencil") { [weak self] in
                guard let self else { return }
                let existing = self.session.activeWorkspace.bookmarkLabel(for: path) ?? ""
                if let next = FileActionPrompts.promptForText(
                    window: self.view.window,
                    title: "Bookmark Label",
                    message: "Set a short sidebar alias for \(DirectoryHistory.displayTitle(for: path)). Leave empty to use the folder name.",
                    initialValue: existing,
                    confirmTitle: "Save",
                    allowEmpty: true
                ) {
                    self.session.setBookmarkLabel(next.isEmpty ? nil : next, for: path)
                }
            })
            if session.activeWorkspace.bookmarkLabel(for: path) != nil {
                menu.addItem(MenuActionItem(title: "Clear Label", symbol: "xmark.circle") { [weak self] in
                    self?.session.setBookmarkLabel(nil, for: path)
                })
            }
            menu.addItem(.separator())
            menu.addItem(MenuActionItem(title: "Remove Bookmark", symbol: "star.slash") { [weak self] in self?.session.togglePinFolder(path) })
            return menu
        case let .recent(path):
            let menu = NSMenu()
            menu.addItem(MenuActionItem(title: "Open in New Tab", symbol: "plus.square.on.square") { [weak self] in self?.onOpenFolderNewTab?(path) })
            menu.addItem(MenuActionItem(title: "Open in Other Pane", symbol: "rectangle.split.2x1") { [weak self] in self?.onOpenFolderOtherPane?(path) })
            menu.addItem(.separator())
            let pinned = session.isFolderPinned(path)
            menu.addItem(MenuActionItem(title: pinned ? "Remove Bookmark" : "Bookmark Folder", symbol: pinned ? "star.slash" : "star") { [weak self] in self?.session.togglePinFolder(path) })
            return menu
        case let .location(_, path, _, _):
            let menu = NSMenu()
            menu.addItem(MenuActionItem(title: "Open in New Tab", symbol: "plus.square.on.square") { [weak self] in self?.onOpenFolderNewTab?(path) })
            menu.addItem(MenuActionItem(title: "Open in Other Pane", symbol: "rectangle.split.2x1") { [weak self] in self?.onOpenFolderOtherPane?(path) })
            menu.addItem(MenuActionItem(title: "Reveal in Finder", symbol: "arrow.up.forward.app") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) })
            menu.addItem(.separator())
            let pinned = session.isFolderPinned(path)
            menu.addItem(MenuActionItem(title: pinned ? "Remove Bookmark" : "Bookmark Folder", symbol: pinned ? "star.slash" : "star") { [weak self] in self?.session.togglePinFolder(path) })
            return menu
        case let .download(_, path, isDirectory):
            let menu = NSMenu()
            menu.addItem(MenuActionItem(title: "Open", symbol: "arrow.up.right.square") { [weak self] in
                if isDirectory { self?.onOpenFolder?(path) } else { self?.onOpenFile?(path, false) }
            })
            menu.addItem(MenuActionItem(title: "Open in New Tab", symbol: "plus.square.on.square") { [weak self] in
                if isDirectory { self?.onOpenFolderNewTab?(path) } else { self?.onOpenFile?(path, true) }
            })
            menu.addItem(MenuActionItem(title: "Quick Look", symbol: "eye") { [weak self] in
                self?.onQuickLook?([URL(fileURLWithPath: path)])
            })
            menu.addItem(.separator())
            menu.addItem(MenuActionItem(title: "Reveal in Finder", symbol: "arrow.up.forward.app") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) })
            return menu
        default: return nil
        }
    }
}
