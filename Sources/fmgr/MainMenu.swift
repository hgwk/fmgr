import AppKit
import FmgrCore

@MainActor
enum MainMenu {
    private static weak var workspaceSubmenu: NSMenu?

    static func build() -> NSMenu {
        let main = NSMenu()
        main.addItem(appMenu())
        main.addItem(fileMenu())
        main.addItem(editMenu())
        main.addItem(viewMenu())
        main.addItem(goMenu())
        main.addItem(workspaceMenu())
        main.addItem(windowMenu())
        main.addItem(helpMenu())
        return main
    }

    private static func item(
        _ title: String,
        action: Selector,
        key: String = "",
        mods: NSEvent.ModifierFlags = [.command],
        target: AnyObject? = nil
    ) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
        menuItem.keyEquivalentModifierMask = mods
        menuItem.target = target
        return menuItem
    }

    private static func appMenu() -> NSMenuItem {
        let menu = NSMenu(title: "fmgr")
        menu.addItem(item("About fmgr", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), mods: []))
        menu.addItem(.separator())
        menu.addItem(item("Settings…", action: #selector(MainWindowController.openSettingsAction(_:)), key: ","))
        menu.addItem(item("Set Up Agent Skill…", action: #selector(MainWindowController.setupAgentSkillAction(_:)), mods: []))
        menu.addItem(.separator())
        menu.addItem(item("Hide fmgr", action: #selector(NSApplication.hide(_:)), key: "h"))
        menu.addItem(item("Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), key: "h", mods: [.command, .option]))
        menu.addItem(item("Show All", action: #selector(NSApplication.unhideAllApplications(_:)), mods: []))
        menu.addItem(.separator())
        menu.addItem(item("Quit fmgr", action: #selector(NSApplication.terminate(_:)), key: "q"))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static func fileMenu() -> NSMenuItem {
        let menu = NSMenu(title: "File")
        menu.addItem(item("New Window", action: #selector(MainWindowController.newWindowAction(_:)), key: "n"))
        menu.addItem(item("New Tab", action: #selector(MainWindowController.newTabAction(_:)), key: "t"))
        menu.addItem(item("New Workspace", action: #selector(MainWindowController.newWorkspaceAction(_:)), key: "n", mods: [.control, .command]))
        menu.addItem(.separator())
        menu.addItem(item("Close Tab", action: #selector(MainWindowController.closeTabAction(_:)), key: "w"))
        menu.addItem(item("Close Window", action: #selector(NSWindow.performClose(_:)), key: "w", mods: [.command, .shift]))
        menu.addItem(item("Reopen Closed Tab", action: #selector(MainWindowController.reopenClosedTabAction(_:)), key: "t", mods: [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("New Folder", action: #selector(MainWindowController.newFolderAction(_:)), key: "n", mods: [.command, .shift]))
        menu.addItem(item("New Folder with Selection…", action: #selector(MainWindowController.newFolderWithSelectionAction(_:)), mods: []))
        menu.addItem(item("Duplicate", action: #selector(MainWindowController.duplicateAction(_:)), mods: []))
        menu.addItem(item("Compress", action: #selector(MainWindowController.compressAction(_:)), mods: []))
        menu.addItem(item("Extract Here", action: #selector(MainWindowController.extractHereAction(_:)), mods: []))
        menu.addItem(item("Rename…", action: #selector(MainWindowController.renameAction(_:)), key: f2Key, mods: []))
        menu.addItem(item("Move to Trash", action: #selector(MainWindowController.trashAction(_:)), key: backspaceKey, mods: [.command]))
        menu.addItem(FinderTagMenuBuilder.menuBarSubmenu())
        menu.addItem(item("Share…", action: #selector(MainWindowController.shareAction(_:)), mods: []))
        menu.addItem(.separator())
        menu.addItem(item("Open in Other Pane", action: #selector(MainWindowController.openInOtherPaneAction(_:)), mods: []))
        menu.addItem(item("Copy to Other Pane", action: #selector(MainWindowController.copyToOtherPaneAction(_:)), key: f5Key, mods: []))
        menu.addItem(item("Move to Other Pane", action: #selector(MainWindowController.moveToOtherPaneAction(_:)), key: f6Key, mods: []))
        menu.addItem(item("Sync Newer to Other Pane…", action: #selector(MainWindowController.syncCompareToOtherPaneAction(_:)), mods: []))
        menu.addItem(item("Add to Stash", action: #selector(MainWindowController.addToStashAction(_:)), key: "e"))
        menu.addItem(.separator())
        menu.addItem(item("Copy Path", action: #selector(MainWindowController.copyPathAction(_:)), key: "c", mods: [.command, .option]))
        menu.addItem(item("Copy Relative Path", action: #selector(MainWindowController.copyRelativePathAction(_:)), mods: []))
        menu.addItem(item("Copy Filename Only", action: #selector(MainWindowController.copyFilenamesAction(_:)), mods: []))
        menu.addItem(item("Copy Agent Paths (NFC)", action: #selector(MainWindowController.copyAgentPathsAction(_:)), key: "c", mods: [.command, .option, .shift]))
        menu.addItem(item("Open in Terminal", action: #selector(MainWindowController.openInTerminalAction(_:)), key: "\r", mods: [.command, .option]))
        menu.addItem(item("Open in Terminal Split", action: #selector(MainWindowController.openInTerminalSplitAction(_:)), mods: []))
        menu.addItem(item("Send Selection to Terminal Pane…", action: #selector(MainWindowController.sendToTerminalPaneAction(_:)), key: "r", mods: [.control, .shift]))
        menu.addItem(item("Reveal in Finder", action: #selector(MainWindowController.revealInFinderAction(_:)), key: "r", mods: [.command, .option]))
        menu.addItem(item("Show Original", action: #selector(MainWindowController.showOriginalAction(_:)), mods: []))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static func editMenu() -> NSMenuItem {
        let menu = NSMenu(title: "Edit")
        menu.addItem(item("Undo", action: Selector(("undo:")), key: "z"))
        menu.addItem(item("Redo", action: Selector(("redo:")), key: "z", mods: [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("Cut", action: #selector(NSText.cut(_:)), key: "x"))
        menu.addItem(item("Copy", action: #selector(NSText.copy(_:)), key: "c"))
        menu.addItem(item("Paste", action: #selector(NSText.paste(_:)), key: "v"))
        menu.addItem(item("Move Item Here", action: #selector(PaneViewController.moveItemHere(_:)), key: "v", mods: [.command, .option]))
        menu.addItem(item("Select All", action: #selector(NSText.selectAll(_:)), key: "a"))
        menu.addItem(item("Deselect All", action: #selector(PaneViewController.deselectAll(_:)), key: "a", mods: [.command, .option]))
        menu.addItem(item("Invert Selection", action: #selector(PaneViewController.invertSelection(_:)), key: "i", mods: [.command, .shift]))
        menu.addItem(item("Select by Pattern…", action: #selector(PaneViewController.selectByPattern(_:)), key: "f", mods: [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item("Find…", action: #selector(MainWindowController.findAction(_:)), key: "f"))
        menu.addItem(item("Find in Subfolders…", action: #selector(MainWindowController.subtreeSearchAction(_:)), key: "f", mods: [.command, .shift]))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static func viewMenu() -> NSMenuItem {
        let menu = NSMenu(title: "View")
        menu.addItem(item("Command Palette…", action: #selector(MainWindowController.showCommandPalette(_:)), key: "p", mods: [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("as List", action: #selector(MainWindowController.listViewAction(_:)), key: "2", mods: [.command, .option]))
        menu.addItem(item("as Columns", action: #selector(MainWindowController.columnViewAction(_:)), key: "3", mods: [.command, .option]))
        menu.addItem(item("as Grid", action: #selector(MainWindowController.gridViewAction(_:)), key: "4", mods: [.command, .option]))
        menu.addItem(SortMenuBuilder.menuBarSubmenu())
        menu.addItem(item("Calculate Folder Sizes", action: #selector(MainWindowController.calculateFolderSizesAction(_:)), mods: []))
        menu.addItem(.separator())
        menu.addItem(item("Toggle Split Pane", action: #selector(MainWindowController.toggleSplitAction(_:)), key: "\\"))
        menu.addItem(item("Sync Navigation", action: #selector(MainWindowController.toggleSyncNavigationAction(_:)), mods: []))
        menu.addItem(item("Compare Panes", action: #selector(MainWindowController.toggleCompareModeAction(_:)), key: "d", mods: [.control, .command]))
        menu.addItem(item("Differences Only", action: #selector(MainWindowController.toggleDifferencesOnlyAction(_:)), key: "d", mods: [.control, .option, .command]))
        menu.addItem(item("Recursive Compare", action: #selector(MainWindowController.toggleRecursiveCompareAction(_:)), mods: []))
        menu.addItem(item("Toggle Sidebar", action: #selector(MainWindowController.toggleSidebarAction(_:)), key: "s", mods: [.command, .control]))
        menu.addItem(item("Toggle Inspector", action: #selector(MainWindowController.toggleInspectorAction(_:)), key: "i", mods: [.command, .option]))
        menu.addItem(item("Reset Layout Proportions", action: #selector(MainWindowController.resetLayoutProportionsAction(_:)), key: "0", mods: [.command, .control]))
        menu.addItem(item("Toggle Stash Shelf", action: #selector(MainWindowController.toggleStashAction(_:)), key: "b", mods: [.command, .shift]))
        menu.addItem(item("Toggle Hidden Files", action: #selector(MainWindowController.toggleHiddenAction(_:)), key: ".", mods: [.command, .shift]))
        menu.addItem(item("Fold Sidecars & Lock Files", action: #selector(MainWindowController.toggleFoldSidecarsAction(_:)), key: "m", mods: [.control, .command]))
        menu.addItem(item("Fold Older Versions", action: #selector(MainWindowController.toggleFoldOlderVersionsAction(_:)), key: "v", mods: [.control, .command]))
        menu.addItem(.separator())
        menu.addItem(item("Pin / Unpin Tab", action: #selector(MainWindowController.togglePinTabAction(_:)), key: "p", mods: [.control, .command]))
        menu.addItem(item("Bookmark / Unbookmark Folder", action: #selector(MainWindowController.togglePinFolderAction(_:)), key: "d", mods: [.command]))
        menu.addItem(.separator())
        menu.addItem(item("Reload", action: #selector(MainWindowController.reloadAction(_:)), key: "r"))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static func goMenu() -> NSMenuItem {
        let menu = NSMenu(title: "Go")
        menu.addItem(item("Back", action: #selector(MainWindowController.goBackAction(_:)), key: "["))
        menu.addItem(item("Forward", action: #selector(MainWindowController.goForwardAction(_:)), key: "]"))
        menu.addItem(item("Enclosing Folder", action: #selector(MainWindowController.goUpAction(_:)), key: upArrowKey, mods: [.command]))
        menu.addItem(.separator())
        menu.addItem(item("Focus Address Bar", action: #selector(MainWindowController.focusOmniboxAction(_:)), key: "l"))
        menu.addItem(item("Quick Jump…", action: #selector(MainWindowController.quickJumpAction(_:)), key: "k"))
        menu.addItem(item("Go to Folder…", action: #selector(MainWindowController.goToFolderAction(_:)), key: "g", mods: [.command, .shift]))
        menu.addItem(item("Select Latest Change", action: #selector(MainWindowController.selectLatestChangeAction(_:)), key: "j", mods: [.command, .shift]))
        menu.addItem(item("Show History…", action: #selector(MainWindowController.showHistoryAction(_:)), key: "y"))
        menu.addItem(.separator())
        menu.addItem(item("Focus Left Pane", action: #selector(MainWindowController.focusLeftPaneAction(_:)), key: leftArrowKey, mods: [.control, .option]))
        menu.addItem(item("Focus Right Pane", action: #selector(MainWindowController.focusRightPaneAction(_:)), key: rightArrowKey, mods: [.control, .option]))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static func workspaceMenu() -> NSMenuItem {
        let menu = NSMenu(title: "Workspace")
        workspaceSubmenu = menu
        menu.addItem(item("New Workspace…", action: #selector(MainWindowController.newWorkspaceAction(_:)), key: "n", mods: [.control, .command]))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    static func updateWorkspaces(session: SessionController, target: MainWindowController? = nil) {
        guard let menu = workspaceSubmenu else { return }
        menu.removeAllItems()
        menu.addItem(item("New Workspace…", action: #selector(MainWindowController.newWorkspaceAction(_:)), key: "n", mods: [.control, .command], target: target))
        menu.addItem(.separator())
        for (index, ws) in session.snapshot.workspaces.enumerated() {
            let title = ws.displayBadge.map { "\($0) \(ws.name)" } ?? ws.name
            let key = index < 9 ? "\(index + 1)" : ""
            let mods: NSEvent.ModifierFlags = index < 9 ? [.control, .option] : []
            let entry = item(
                title,
                action: #selector(MainWindowController.switchWorkspaceByTag(_:)),
                key: key,
                mods: mods,
                target: target
            )
            entry.tag = index
            entry.state = (ws.id == session.snapshot.activeWorkspaceID) ? .on : .off
            menu.addItem(entry)
        }
    }

    private static func windowMenu() -> NSMenuItem {
        let menu = NSMenu(title: "Window")
        menu.addItem(item("Minimize", action: #selector(NSWindow.performMiniaturize(_:)), key: "m"))
        menu.addItem(item("Zoom", action: #selector(NSWindow.performZoom(_:)), mods: []))
        menu.addItem(.separator())
        menu.addItem(item("Show Previous Tab", action: #selector(MainWindowController.previousTabAction(_:)), key: "[", mods: [.command, .shift]))
        menu.addItem(item("Show Next Tab", action: #selector(MainWindowController.nextTabAction(_:)), key: "]", mods: [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), mods: []))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    /// Registering `NSApp.helpMenu` makes AppKit add its menu search field.
    private static func helpMenu() -> NSMenuItem {
        let menu = NSMenu(title: "Help")
        let links = [
            ("fmgr Help", "https://github.com/hgwk/fmgr#readme"),
            ("Keyboard Shortcuts", "https://github.com/hgwk/fmgr#keyboard-shortcuts"),
            ("Report an Issue", "https://github.com/hgwk/fmgr/issues"),
        ]
        for (title, address) in links {
            let entry = item(title, action: #selector(HelpLinkOpener.openLink(_:)), mods: [], target: HelpLinkOpener.shared)
            entry.representedObject = URL(string: address)
            menu.addItem(entry)
        }
        NSApp.helpMenu = menu
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static let backspaceKey = String(UnicodeScalar(NSBackspaceCharacter)!)
    private static let f2Key = String(UnicodeScalar(NSF2FunctionKey)!)
    private static let f5Key = String(UnicodeScalar(NSF5FunctionKey)!)
    private static let f6Key = String(UnicodeScalar(NSF6FunctionKey)!)
    private static let upArrowKey = String(UnicodeScalar(NSUpArrowFunctionKey)!)
    private static let leftArrowKey = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
    private static let rightArrowKey = String(UnicodeScalar(NSRightArrowFunctionKey)!)
}

/// `NSMenuItem.target` is weak, so the shared instance keeps the Help links alive.
@MainActor
private final class HelpLinkOpener: NSObject {
    static let shared = HelpLinkOpener()

    @objc func openLink(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(url)
    }
}
