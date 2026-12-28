import AppKit
import FmgrCore

/// Shared `Sort By` submenu builder for the main `View` menu and pane context menus.
@MainActor
enum SortMenuBuilder {
    static let orderedKeys: [FileSortKey] = [.name, .modifiedDate, .size, .kind]

    static func label(for key: FileSortKey) -> String {
        switch key {
        case .name: return "Name"
        case .modifiedDate: return "Date Modified"
        case .size: return "Size"
        case .kind: return "Kind"
        }
    }

    static func symbol(for key: FileSortKey) -> String {
        switch key {
        case .name: return "textformat"
        case .modifiedDate: return "clock"
        case .size: return "internaldrive"
        case .kind: return "tag"
        }
    }

    static func tag(for key: FileSortKey) -> Int {
        switch key {
        case .name: return 0
        case .modifiedDate: return 1
        case .size: return 2
        case .kind: return 3
        }
    }

    static func sortKey(forTag tag: Int) -> FileSortKey? {
        orderedKeys.first { self.tag(for: $0) == tag }
    }

    static func menuBarSubmenu() -> NSMenuItem {
        let menu = NSMenu(title: "Sort By")
        for key in orderedKeys {
            let item = NSMenuItem(
                title: label(for: key),
                action: #selector(MainWindowController.setSortKeyAction(_:)),
                keyEquivalent: ""
            )
            item.target = nil
            item.tag = tag(for: key)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let ascending = NSMenuItem(
            title: "Ascending",
            action: #selector(MainWindowController.setSortOrderAction(_:)),
            keyEquivalent: ""
        )
        ascending.target = nil
        ascending.tag = 1
        menu.addItem(ascending)
        let descending = NSMenuItem(
            title: "Descending",
            action: #selector(MainWindowController.setSortOrderAction(_:)),
            keyEquivalent: ""
        )
        descending.target = nil
        descending.tag = 0
        menu.addItem(descending)
        menu.addItem(.separator())
        let groupItem = NSMenuItem(
            title: "Group by Date Modified",
            action: #selector(MainWindowController.toggleGroupByDateAction(_:)),
            keyEquivalent: ""
        )
        groupItem.target = nil
        groupItem.image = MenuActionItem.symbolImage("calendar")
        menu.addItem(groupItem)

        let root = NSMenuItem(title: "Sort By", action: nil, keyEquivalent: "")
        root.submenu = menu
        return root
    }

    static func contextSubmenu(
        sortKey: FileSortKey,
        ascending: Bool,
        isGroupedByDate: Bool,
        onChange: @escaping @MainActor (FileSortKey, Bool) -> Void,
        onToggleGroupByDate: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let menu = NSMenu(title: "Sort By")
        for key in orderedKeys {
            let item = MenuActionItem(title: label(for: key), symbol: symbol(for: key)) {
                onChange(key, ascending)
            }
            item.state = (key == sortKey) ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let ascItem = MenuActionItem(title: "Ascending", symbol: "arrow.up") {
            onChange(sortKey, true)
        }
        ascItem.state = ascending ? .on : .off
        menu.addItem(ascItem)
        let descItem = MenuActionItem(title: "Descending", symbol: "arrow.down") {
            onChange(sortKey, false)
        }
        descItem.state = !ascending ? .on : .off
        menu.addItem(descItem)
        menu.addItem(.separator())
        let groupItem = MenuActionItem(title: "Group by Date Modified", symbol: "calendar", handler: onToggleGroupByDate)
        groupItem.state = isGroupedByDate ? .on : .off
        menu.addItem(groupItem)

        let root = NSMenuItem(title: "Sort By", action: nil, keyEquivalent: "")
        root.image = MenuActionItem.symbolImage("arrow.up.arrow.down")
        root.submenu = menu
        return root
    }
}
