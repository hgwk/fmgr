import AppKit
import FmgrCore

@MainActor
final class MenuActionItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, keyEquivalent: String = "", handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: keyEquivalent)
        self.target = self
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
        let rename: @MainActor () -> Void
        let trash: @MainActor () -> Void
        let togglePinFolder: @MainActor (String) -> Void
        let copyPath: @MainActor () -> Void
        let copyAgentPaths: @MainActor () -> Void
        let openInTerminal: @MainActor () -> Void
        let openInTerminalSplit: (@MainActor () -> Void)?
        let sendToTerminalPane: (@MainActor () -> Void)?
        let revealInFinder: @MainActor () -> Void
        let newFolder: @MainActor () -> Void
        let reload: @MainActor () -> Void
        let toggleHidden: @MainActor () -> Void
        let sortKey: FileSortKey
        let sortAscending: Bool
        let onSortChange: @MainActor (FileSortKey, Bool) -> Void
        let currentDirectoryPath: String
    }

    static func entryMenu(_ actions: EntryActions) -> NSMenu {
        let menu = NSMenu()
        if actions.entries.isEmpty {
            menu.addItem(MenuActionItem(title: "New Folder…", handler: actions.newFolder))
            let pasteItem = MenuActionItem(title: "Paste", handler: actions.pasteFiles)
            pasteItem.isEnabled = actions.canPasteFiles
            menu.addItem(pasteItem)
            let moveHereItem = MenuActionItem(title: "Move Item Here", handler: actions.moveFilesHere)
            moveHereItem.isEnabled = actions.canPasteFiles
            menu.addItem(moveHereItem)
            menu.addItem(.separator())
            menu.addItem(MenuActionItem(title: "Reload", handler: actions.reload))
            menu.addItem(MenuActionItem(title: "Toggle Hidden Files", handler: actions.toggleHidden))
            menu.addItem(SortMenuBuilder.contextSubmenu(
                sortKey: actions.sortKey,
                ascending: actions.sortAscending,
                onChange: actions.onSortChange
            ))
            menu.addItem(.separator())
            let pinned = actions.isFolderPinned(actions.currentDirectoryPath)
            menu.addItem(MenuActionItem(
                title: pinned ? "Unpin Folder from Workspace" : "Pin Folder to Workspace",
                handler: { actions.togglePinFolder(actions.currentDirectoryPath) }
            ))
            menu.addItem(MenuActionItem(title: "Add to Stash", handler: actions.addToStash))
            menu.addItem(MenuActionItem(title: "Copy Path", handler: actions.copyPath))
            menu.addItem(MenuActionItem(title: "Copy Agent Paths (NFC)", handler: actions.copyAgentPaths))
            menu.addItem(MenuActionItem(title: "Open in Terminal", handler: actions.openInTerminal))
            if let openSplit = actions.openInTerminalSplit {
                menu.addItem(MenuActionItem(title: "Open in Terminal Split", handler: openSplit))
            }
            if let sendPane = actions.sendToTerminalPane {
                menu.addItem(MenuActionItem(title: "Send to Terminal Pane…", handler: sendPane))
            }
            menu.addItem(MenuActionItem(title: "Reveal in Finder", handler: actions.revealInFinder))
            return menu
        }

        let single = actions.entries.count == 1 ? actions.entries[0] : nil
        menu.addItem(MenuActionItem(title: "Open", handler: actions.open))
        menu.addItem(MenuActionItem(title: "Quick Look", handler: actions.quickLook))
        if actions.entries.contains(where: { $0.cloudStatus == .cloudOnly }) {
            menu.addItem(MenuActionItem(title: "Download Now", handler: actions.downloadCloudItems))
        }
        let webImages = actions.entries.filter {
            !$0.isTraversableDirectory && $0.cloudStatus != .cloudOnly && ImageWebExporter.isSupportedImage($0.url)
        }
        if !webImages.isEmpty {
            let label = webImages.count == 1 ? "Save Web Copy (2048px JPEG)" : "Save Web Copies (2048px JPEG)"
            menu.addItem(MenuActionItem(title: label, handler: actions.exportWebCopies))
        }
        if let entry = single, entry.isTraversableDirectory {
            menu.addItem(MenuActionItem(title: "Open in New Tab", handler: { actions.openInNewTab(entry) }))
            menu.addItem(MenuActionItem(title: "Open in Other Pane", handler: { actions.openInOtherPane(entry) }))
            let pinned = actions.isFolderPinned(entry.path)
            menu.addItem(MenuActionItem(
                title: pinned ? "Unpin from Workspace" : "Pin to Workspace",
                handler: { actions.togglePinFolder(entry.path) }
            ))
        }
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "Copy", handler: actions.copyFiles))
        if actions.canPasteFiles {
            menu.addItem(MenuActionItem(title: "Paste", handler: actions.pasteFiles))
        }
        menu.addItem(MenuActionItem(title: "Copy to Other Pane", handler: actions.copyToOtherPane))
        menu.addItem(MenuActionItem(title: "Move to Other Pane", handler: actions.moveToOtherPane))
        menu.addItem(MenuActionItem(title: "Add to Stash", handler: actions.addToStash))
        menu.addItem(.separator())
        let renameTitle = single != nil ? "Rename…" : "Rename \(actions.entries.count) Items…"
        menu.addItem(MenuActionItem(title: renameTitle, handler: actions.rename))
        menu.addItem(MenuActionItem(title: "Move to Trash", handler: actions.trash))
        menu.addItem(.separator())
        menu.addItem(MenuActionItem(title: "Copy Path", handler: actions.copyPath))
        menu.addItem(MenuActionItem(title: "Copy Agent Paths (NFC)", handler: actions.copyAgentPaths))
        menu.addItem(MenuActionItem(title: "Open in Terminal", handler: actions.openInTerminal))
        if let openSplit = actions.openInTerminalSplit {
            menu.addItem(MenuActionItem(title: "Open in Terminal Split", handler: openSplit))
        }
        if let sendPane = actions.sendToTerminalPane {
            menu.addItem(MenuActionItem(title: "Send to Terminal Pane…", handler: sendPane))
        }
        menu.addItem(MenuActionItem(title: "Reveal in Finder", handler: actions.revealInFinder))
        menu.addItem(.separator())
        menu.addItem(SortMenuBuilder.contextSubmenu(
            sortKey: actions.sortKey,
            ascending: actions.sortAscending,
            onChange: actions.onSortChange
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
            menu.addItem(MenuActionItem(title: "Return to Pinned Folder", handler: resetPin))
        }
        menu.addItem(MenuActionItem(title: isPinned ? "Unpin Tab" : "Pin Tab", handler: togglePin))
        menu.addItem(MenuActionItem(title: "Duplicate Tab", handler: duplicate))
        menu.addItem(MenuActionItem(title: "Open in Other Pane", handler: openInOtherPane))
        menu.addItem(.separator())
        let closeItem = MenuActionItem(title: "Close Tab", handler: close)
        closeItem.isEnabled = canClose
        menu.addItem(closeItem)
        let closeOthersItem = MenuActionItem(title: "Close Other Unpinned Tabs", handler: closeOthers)
        closeOthersItem.isEnabled = canClose
        menu.addItem(closeOthersItem)
        let reopenItem = MenuActionItem(title: "Reopen Closed Tab", handler: reopenClosed)
        reopenItem.isEnabled = canReopenClosed
        menu.addItem(reopenItem)
        return menu
    }
}
