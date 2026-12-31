import AppKit
import FmgrCore

@MainActor
final class MenuActionItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    static func symbolImage(_ name: String) -> NSImage? {
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let configured = image.withSymbolConfiguration(config) ?? image
        configured.isTemplate = true
        return configured
    }

    init(title: String, symbol: String? = nil, keyEquivalent: String = "", handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: keyEquivalent)
        self.target = self
        if let symbol {
            self.image = Self.symbolImage(symbol)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    @objc private func invoke() {
        handler()
    }
}

@MainActor
enum ContextMenuBuilder {
    struct EntryActions {
        let entries: [FileEntry]
        let isFolderPinned: @MainActor (String) -> Bool
        let canPasteFiles: Bool
        let open: @MainActor () -> Void
        let quickLook: @MainActor () -> Void
        let downloadCloudItems: @MainActor () -> Void
        let exportWebCopies: @MainActor () -> Void
        let openInNewTab: @MainActor (FileEntry) -> Void
        let openInOtherPane: @MainActor (FileEntry) -> Void
        let copyFiles: @MainActor () -> Void
        let pasteFiles: @MainActor () -> Void
        let moveFilesHere: @MainActor () -> Void
        let copyToOtherPane: @MainActor () -> Void
        let moveToOtherPane: @MainActor () -> Void
        let addToStash: @MainActor () -> Void
        let duplicate: @MainActor () -> Void
        let newFolderWithSelection: @MainActor () -> Void
        let compress: @MainActor () -> Void
        /// Nil unless the target is a single supported archive.
        let extractHere: (@MainActor () -> Void)?
        let rename: @MainActor () -> Void
        let trash: @MainActor () -> Void
        let setTag: @MainActor (FinderTagColor, Bool) -> Void
        let clearTags: @MainActor () -> Void
        let togglePinFolder: @MainActor (String) -> Void
        let copyPath: @MainActor () -> Void
        let copyRelativePath: @MainActor () -> Void
        let copyFilenames: @MainActor () -> Void
        let copyAgentPaths: @MainActor () -> Void
        let openInTerminal: @MainActor () -> Void
        let openInTerminalSplit: (@MainActor () -> Void)?
        let sendToTerminalPane: (@MainActor () -> Void)?
        let revealInFinder: @MainActor () -> Void
        /// Nil unless the target is a single symlink or Finder alias.
        let showOriginal: (@MainActor () -> Void)?
        let newFolder: @MainActor () -> Void
        let reload: @MainActor () -> Void
        let isShowingHidden: Bool
        let toggleHidden: @MainActor () -> Void
        let sortKey: FileSortKey
        let sortAscending: Bool
        let isGroupedByDate: Bool
        let onSortChange: @MainActor (FileSortKey, Bool) -> Void
        let onToggleGroupByDate: @MainActor () -> Void
        let currentDirectoryPath: String
    }

    static func entryMenu(_ actions: EntryActions) -> NSMenu {
        let menu = NSMenu()
        if actions.entries.isEmpty {
            menu.addItem(MenuActionItem(title: "New Folder…", symbol: "folder.badge.plus", handler: actions.newFolder))
            let pasteItem = MenuActionItem(title: "Paste", symbol: "doc.on.clipboard", handler: actions.pasteFiles)
            pasteItem.isEnabled = actions.canPasteFiles
            menu.addItem(pasteItem)
            let moveHereItem = MenuActionItem(title: "Move Item Here", symbol: "arrow.right.doc.on.clipboard", handler: actions.moveFilesHere)
            moveHereItem.isEnabled = actions.canPasteFiles
            menu.addItem(moveHereItem)
            menu.addItem(.separator())
            menu.addItem(MenuActionItem(title: "Reload", symbol: "arrow.clockwise", handler: actions.reload))
            menu.addItem(MenuActionItem(title: "Toggle Hidden Files", symbol: actions.isShowingHidden ? "eye.slash" : "eye", handler: actions.toggleHidden))
            menu.addItem(SortMenuBuilder.contextSubmenu(
                sortKey: actions.sortKey,
                ascending: actions.sortAscending,
                isGroupedByDate: actions.isGroupedByDate,
                onChange: actions.onSortChange,
                onToggleGroupByDate: actions.onToggleGroupByDate
            ))
            menu.addItem(.separator())
            let pinned = actions.isFolderPinned(actions.currentDirectoryPath)
            menu.addItem(MenuActionItem(
                title: pinned ? "Unpin Folder from Workspace" : "Pin Folder to Workspace",
                symbol: pinned ? "star.slash" : "star",
                handler: { actions.togglePinFolder(actions.currentDirectoryPath) }
            ))
            menu.addItem(MenuActionItem(title: "Add to Stash", symbol: "tray.and.arrow.down", handler: actions.addToStash))
            menu.addItem(MenuActionItem(title: "Copy Path", symbol: "link", handler: actions.copyPath))
            menu.addItem(MenuActionItem(title: "Copy Agent Paths (NFC)", symbol: "doc.text", handler: actions.copyAgentPaths))
            menu.addItem(MenuActionItem(title: "Open in Terminal", symbol: "terminal", handler: actions.openInTerminal))
            if let openSplit = actions.openInTerminalSplit {
                menu.addItem(MenuActionItem(title: "Open in Terminal Split", symbol: "rectangle.split.2x1", handler: openSplit))
            }
            if let sendPane = actions.sendToTerminalPane {
                menu.addItem(MenuActionItem(title: "Send to Terminal Pane…", symbol: "paperplane", handler: sendPane))
            }
            menu.addItem(MenuActionItem(title: "Reveal in Finder", symbol: "arrow.up.forward.app", handler: actions.revealInFinder))
            return menu
        }

        let single = actions.entries.count == 1 ? actions.entries[0] : nil
        menu.addItem(MenuActionItem(title: "Open", symbol: "arrow.up.right.square", handler: actions.open))
        menu.addItem(OpenWithMenuBuilder.menuItem(for: actions.entries.map(\.url)))
        menu.addItem(MenuActionItem(title: "Quick Look", symbol: "eye", handler: actions.quickLook))
        if actions.entries.contains(where: { $0.cloudStatus == .cloudOnly }) {
            menu.addItem(MenuActionItem(title: "Download Now", symbol: "icloud.and.arrow.down", handler: actions.downloadCloudItems))
        }
        let webImages = actions.entries.filter {
            !$0.isTraversableDirectory && $0.cloudStatus != .cloudOnly && ImageWebExporter.isSupportedImage($0.url)
        }
        if !webImages.isEmpty {
            let label = webImages.count == 1 ? "Save Web Copy (2048px JPEG)" : "Save Web Copies (2048px JPEG)"
            menu.addItem(MenuActionItem(title: label, symbol: "square.and.arrow.down", handler: actions.exportWebCopies))
        }
        if let entry = single, entry.isTraversableDirectory {
            menu.addItem(MenuActionItem(title: "Open in New Tab", symbol: "plus.square.on.square", handler: { actions.openInNewTab(entry) }))
            menu.addItem(MenuActionItem(title: "Open in Other Pane", symbol: "rectangle.split.2x1", handler: { actions.openInOtherPane(entry) }))
            let pinned = actions.isFolderPinned(entry.path)
            menu.addItem(MenuActionItem(
                title: pinned ? "Unpin from Workspace" : "Pin to Workspace",
                symbol: pinned ? "star.slash" : "star",
                handler: { actions.togglePinFolder(entry.path) }
            ))
        }
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "Copy", symbol: "doc.on.doc", handler: actions.copyFiles))
        if actions.canPasteFiles {
            menu.addItem(MenuActionItem(title: "Paste", symbol: "doc.on.clipboard", handler: actions.pasteFiles))
        }
        menu.addItem(MenuActionItem(title: "Copy to Other Pane", symbol: "arrow.right.square", handler: actions.copyToOtherPane))
        menu.addItem(MenuActionItem(title: "Move to Other Pane", symbol: "arrow.right.circle", handler: actions.moveToOtherPane))
        menu.addItem(MenuActionItem(title: "Add to Stash", symbol: "tray.and.arrow.down", handler: actions.addToStash))
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "Duplicate", symbol: "plus.rectangle.on.rectangle", handler: actions.duplicate))
        menu.addItem(MenuActionItem(title: "New Folder with Selection…", symbol: "folder.badge.plus", handler: actions.newFolderWithSelection))
        menu.addItem(MenuActionItem(title: "Compress", symbol: "archivebox", handler: actions.compress))
        if let extractHere = actions.extractHere {
            menu.addItem(MenuActionItem(title: "Extract Here", symbol: "doc.zipper", handler: extractHere))
        }
        let renameTitle = single != nil ? "Rename…" : "Rename \(actions.entries.count) Items…"
        menu.addItem(MenuActionItem(title: renameTitle, symbol: "pencil", handler: actions.rename))
        menu.addItem(MenuActionItem(title: "Move to Trash", symbol: "trash", handler: actions.trash))
        menu.addItem(FinderTagMenuBuilder.contextSubmenu(entries: actions.entries, onSet: actions.setTag, onClear: actions.clearTags))
        if let share = ShareMenuBuilder.contextItem(for: actions.entries.map(\.url)) { menu.addItem(share) }
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "Copy Path", symbol: "link", handler: actions.copyPath))
        menu.addItem(MenuActionItem(title: "Copy Relative Path", symbol: "arrow.turn.down.right", handler: actions.copyRelativePath))
        menu.addItem(MenuActionItem(title: "Copy Filename Only", symbol: "character.cursor.ibeam", handler: actions.copyFilenames))
        menu.addItem(MenuActionItem(title: "Copy Agent Paths (NFC)", symbol: "doc.text", handler: actions.copyAgentPaths))
        menu.addItem(MenuActionItem(title: "Open in Terminal", symbol: "terminal", handler: actions.openInTerminal))
        if let openSplit = actions.openInTerminalSplit {
            menu.addItem(MenuActionItem(title: "Open in Terminal Split", symbol: "rectangle.split.2x1", handler: openSplit))
        }
        if let sendPane = actions.sendToTerminalPane {
            menu.addItem(MenuActionItem(title: "Send to Terminal Pane…", symbol: "paperplane", handler: sendPane))
        }
        menu.addItem(MenuActionItem(title: "Reveal in Finder", symbol: "arrow.up.forward.app", handler: actions.revealInFinder))
        if let showOriginal = actions.showOriginal {
            menu.addItem(MenuActionItem(title: "Show Original", symbol: "arrowshape.turn.up.right", handler: showOriginal))
        }
        menu.addItem(.separator())
        menu.addItem(SortMenuBuilder.contextSubmenu(
            sortKey: actions.sortKey,
            ascending: actions.sortAscending,
            isGroupedByDate: actions.isGroupedByDate,
            onChange: actions.onSortChange,
            onToggleGroupByDate: actions.onToggleGroupByDate
        ))
        return menu
    }

    static func tabMenu(
        isPinned: Bool,
        isAwayFromPin: Bool = false,
        canClose: Bool,
        canReopenClosed: Bool,
        resetPin: (@MainActor () -> Void)? = nil,
        togglePin: @escaping @MainActor () -> Void,
        duplicate: @escaping @MainActor () -> Void,
        openInOtherPane: @escaping @MainActor () -> Void,
        close: @escaping @MainActor () -> Void,
        closeOthers: @escaping @MainActor () -> Void,
        reopenClosed: @escaping @MainActor () -> Void
    ) -> NSMenu {
        let menu = NSMenu()
        if isAwayFromPin, let resetPin {
            menu.addItem(MenuActionItem(title: "Return to Pinned Folder", symbol: "arrow.uturn.backward", handler: resetPin))
        }
        menu.addItem(MenuActionItem(title: isPinned ? "Unpin Tab" : "Pin Tab", symbol: isPinned ? "pin.slash" : "pin", handler: togglePin))
        menu.addItem(MenuActionItem(title: "Duplicate Tab", symbol: "plus.square.on.square", handler: duplicate))
        menu.addItem(MenuActionItem(title: "Open in Other Pane", symbol: "rectangle.split.2x1", handler: openInOtherPane))
        menu.addItem(.separator())
        let closeItem = MenuActionItem(title: "Close Tab", symbol: "xmark", handler: close)
        closeItem.isEnabled = canClose
        menu.addItem(closeItem)
        let closeOthersItem = MenuActionItem(title: "Close Other Unpinned Tabs", symbol: "xmark.square", handler: closeOthers)
        closeOthersItem.isEnabled = canClose
        menu.addItem(closeOthersItem)
        let reopenItem = MenuActionItem(title: "Reopen Closed Tab", symbol: "arrow.counterclockwise", handler: reopenClosed)
        reopenItem.isEnabled = canReopenClosed
        menu.addItem(reopenItem)
        return menu
    }
}
