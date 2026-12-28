import AppKit
import FmgrCore

@MainActor
enum MainMenu {
    private static weak var workspaceSubmenu: NSMenu?

    static func build(target: MainWindowController) -> NSMenu {
        let main = NSMenu()
        main.addItem(appMenu(target: target))
        main.addItem(fileMenu(target: target))
        main.addItem(editMenu(target: target))
        main.addItem(viewMenu(target: target))
        main.addItem(goMenu(target: target))
        main.addItem(workspaceMenu(target: target))
        main.addItem(windowMenu())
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

    private static func appMenu(target: MainWindowController) -> NSMenuItem {
        let menu = NSMenu(title: "fmgr")
        menu.addItem(item("About fmgr", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), mods: []))
        menu.addItem(.separator())
        menu.addItem(item("Settings…", action: #selector(MainWindowController.openSettingsAction(_:)), key: ",", target: target))
        menu.addItem(item("Set Up Agent Skill…", action: #selector(MainWindowController.setupAgentSkillAction(_:)), mods: [], target: target))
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

    private static func fileMenu(target: MainWindowController) -> NSMenuItem {
        let menu = NSMenu(title: "File")
        menu.addItem(item("New Tab", action: #selector(MainWindowController.newTabAction(_:)), key: "t", target: target))
        menu.addItem(item("New Workspace", action: #selector(MainWindowController.newWorkspaceAction(_:)), key: "n", mods: [.control, .command], target: target))
        menu.addItem(.separator())
        menu.addItem(item("Close Tab", action: #selector(MainWindowController.closeTabAction(_:)), key: "w", target: target))
        menu.addItem(item("Reopen Closed Tab", action: #selector(MainWindowController.reopenClosedTabAction(_:)), key: "t", mods: [.command, .shift], target: target))
        menu.addItem(.separator())
        menu.addItem(item("New Folder", action: #selector(MainWindowController.newFolderAction(_:)), key: "n", mods: [.command, .shift], target: target))
        menu.addItem(item("Rename…", action: #selector(MainWindowController.renameAction(_:)), key: f2Key, mods: [], target: target))
        menu.addItem(item("Move to Trash", action: #selector(MainWindowController.trashAction(_:)), key: backspaceKey, mods: [.command], target: target))
        menu.addItem(.separator())
        menu.addItem(item("Open in Other Pane", action: #selector(MainWindowController.openInOtherPaneAction(_:)), mods: [], target: target))
        menu.addItem(item("Copy to Other Pane", action: #selector(MainWindowController.copyToOtherPaneAction(_:)), mods: [], target: target))
        menu.addItem(item("Move to Other Pane", action: #selector(MainWindowController.moveToOtherPaneAction(_:)), mods: [], target: target))
        menu.addItem(item("Sync Newer to Other Pane…", action: #selector(MainWindowController.syncCompareToOtherPaneAction(_:)), mods: [], target: target))
        menu.addItem(item("Add to Stash", action: #selector(MainWindowController.addToStashAction(_:)), key: "e", target: target))
        menu.addItem(.separator())
        menu.addItem(item("Copy Path", action: #selector(MainWindowController.copyPathAction(_:)), key: "c", mods: [.command, .option], target: target))
        menu.addItem(item("Copy Agent Paths (NFC)", action: #selector(MainWindowController.copyAgentPathsAction(_:)), key: "c", mods: [.command, .option, .shift], target: target))
        menu.addItem(item("Open in Terminal", action: #selector(MainWindowController.openInTerminalAction(_:)), key: "\r", mods: [.command, .option], target: target))
        menu.addItem(item("Open in Terminal Split", action: #selector(MainWindowController.openInTerminalSplitAction(_:)), mods: [], target: target))
        menu.addItem(item("Send Selection to Terminal Pane…", action: #selector(MainWindowController.sendToTerminalPaneAction(_:)), key: "r", mods: [.control, .shift], target: target))
        menu.addItem(item("Reveal in Finder", action: #selector(MainWindowController.revealInFinderAction(_:)), key: "r", mods: [.command, .option], target: target))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static func editMenu(target: MainWindowController) -> NSMenuItem {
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
        menu.addItem(.separator())
        menu.addItem(item("Find…", action: #selector(MainWindowController.findAction(_:)), key: "f", target: target))
        menu.addItem(item("Find in Subfolders…", action: #selector(MainWindowController.subtreeSearchAction(_:)), key: "f", mods: [.command, .shift], target: target))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static func viewMenu(target: MainWindowController) -> NSMenuItem {
        let menu = NSMenu(title: "View")
        menu.addItem(item("as List", action: #selector(MainWindowController.listViewAction(_:)), key: "2", mods: [.command, .option], target: target))
        menu.addItem(item("as Columns", action: #selector(MainWindowController.columnViewAction(_:)), key: "3", mods: [.command, .option], target: target))
        menu.addItem(item("as Grid", action: #selector(MainWindowController.gridViewAction(_:)), key: "4", mods: [.command, .option], target: target))
        menu.addItem(.separator())
        menu.addItem(item("Toggle Split Pane", action: #selector(MainWindowController.toggleSplitAction(_:)), key: "\\", target: target))
        menu.addItem(item("Compare Panes", action: #selector(MainWindowController.toggleCompareModeAction(_:)), key: "d", mods: [.control, .command], target: target))
        menu.addItem(item("Differences Only", action: #selector(MainWindowController.toggleDifferencesOnlyAction(_:)), key: "d", mods: [.control, .option, .command], target: target))
        menu.addItem(item("Recursive Compare", action: #selector(MainWindowController.toggleRecursiveCompareAction(_:)), mods: [], target: target))
        menu.addItem(item("Toggle Sidebar", action: #selector(MainWindowController.toggleSidebarAction(_:)), key: "s", mods: [.command, .control], target: target))
        menu.addItem(item("Toggle Inspector", action: #selector(MainWindowController.toggleInspectorAction(_:)), key: "i", mods: [.command, .option], target: target))
        menu.addItem(item("Toggle Stash Shelf", action: #selector(MainWindowController.toggleStashAction(_:)), key: "b", mods: [.command, .shift], target: target))
        menu.addItem(item("Toggle Hidden Files", action: #selector(MainWindowController.toggleHiddenAction(_:)), key: ".", mods: [.command, .shift], target: target))
        menu.addItem(item("Fold Sidecars & Lock Files", action: #selector(MainWindowController.toggleFoldSidecarsAction(_:)), key: "m", mods: [.control, .command], target: target))
        menu.addItem(item("Fold Older Versions", action: #selector(MainWindowController.toggleFoldOlderVersionsAction(_:)), key: "v", mods: [.control, .command], target: target))
        menu.addItem(.separator())
        menu.addItem(item("Pin / Unpin Tab", action: #selector(MainWindowController.togglePinTabAction(_:)), key: "p", mods: [.control, .command], target: target))
        menu.addItem(item("Bookmark / Unbookmark Folder", action: #selector(MainWindowController.togglePinFolderAction(_:)), key: "d", mods: [.command], target: target))
        menu.addItem(.separator())
        menu.addItem(item("Reload", action: #selector(MainWindowController.reloadAction(_:)), key: "r", target: target))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static func goMenu(target: MainWindowController) -> NSMenuItem {
        let menu = NSMenu(title: "Go")
        menu.addItem(item("Back", action: #selector(MainWindowController.goBackAction(_:)), key: "[", target: target))
        menu.addItem(item("Forward", action: #selector(MainWindowController.goForwardAction(_:)), key: "]", target: target))
        menu.addItem(item("Enclosing Folder", action: #selector(MainWindowController.goUpAction(_:)), key: upArrowKey, mods: [.command], target: target))
        menu.addItem(.separator())
        menu.addItem(item("Focus Address Bar", action: #selector(MainWindowController.focusOmniboxAction(_:)), key: "l", target: target))
        menu.addItem(item("Quick Jump…", action: #selector(MainWindowController.quickJumpAction(_:)), key: "k", target: target))
        menu.addItem(item("Go to Folder…", action: #selector(MainWindowController.goToFolderAction(_:)), key: "g", mods: [.command, .shift], target: target))
        menu.addItem(item("Select Latest Change", action: #selector(MainWindowController.selectLatestChangeAction(_:)), key: "j", mods: [.command, .shift], target: target))
        menu.addItem(item("Show History…", action: #selector(MainWindowController.showHistoryAction(_:)), key: "y", target: target))
        menu.addItem(.separator())
        menu.addItem(item("Focus Left Pane", action: #selector(MainWindowController.focusLeftPaneAction(_:)), key: leftArrowKey, mods: [.control, .option], target: target))
        menu.addItem(item("Focus Right Pane", action: #selector(MainWindowController.focusRightPaneAction(_:)), key: rightArrowKey, mods: [.control, .option], target: target))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static func workspaceMenu(target: MainWindowController) -> NSMenuItem {
        let menu = NSMenu(title: "Workspace")
        workspaceSubmenu = menu
        menu.addItem(item("New Workspace…", action: #selector(MainWindowController.newWorkspaceAction(_:)), key: "n", mods: [.control, .command], target: target))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    static func updateWorkspaces(session: SessionController, target: MainWindowController) {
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
        menu.addItem(item("Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), mods: []))
        let root = NSMenuItem()
        root.submenu = menu
        return root
    }

    private static let backspaceKey = String(UnicodeScalar(NSBackspaceCharacter)!)
    private static let f2Key = String(UnicodeScalar(NSF2FunctionKey)!)
    private static let upArrowKey = String(UnicodeScalar(NSUpArrowFunctionKey)!)
    private static let leftArrowKey = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
    private static let rightArrowKey = String(UnicodeScalar(NSRightArrowFunctionKey)!)
}
