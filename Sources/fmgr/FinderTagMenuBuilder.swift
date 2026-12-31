import AppKit
import FmgrCore

/// Shared `Tags` submenu for the `File` menu and pane context menus.
@MainActor
enum FinderTagMenuBuilder {
    static func menuBarSubmenu() -> NSMenuItem {
        let menu = NSMenu(title: "Tags")
        for color in FinderTagColor.allCases {
            let item = NSMenuItem(title: color.name, action: #selector(MainWindowController.toggleFinderTagAction(_:)), keyEquivalent: "")
            item.tag = color.rawValue
            item.image = dotImage(color)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Clear Tags", action: #selector(MainWindowController.clearFinderTagsAction(_:)), keyEquivalent: ""))
        return root(menu)
    }

    static func contextSubmenu(
        entries: [FileEntry],
        onSet: @escaping @MainActor (FinderTagColor, Bool) -> Void,
        onClear: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let menu = NSMenu(title: "Tags")
        menu.autoenablesItems = false
        let tagLists = entries.map(\.tags)
        for color in FinderTagColor.allCases {
            let state = FinderTags.state(of: color, in: tagLists)
            let item = MenuActionItem(title: color.name) { onSet(color, state != .on) }
            item.image = dotImage(color)
            item.state = controlState(for: state)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let clear = MenuActionItem(title: "Clear Tags", handler: onClear)
        clear.isEnabled = tagLists.contains { !$0.isEmpty }
        menu.addItem(clear)
        let item = root(menu)
        item.image = MenuActionItem.symbolImage("tag")
        return item
    }

    static func controlState(for state: FinderTagState) -> NSControl.StateValue {
        switch state {
        case .off: return .off
        case .mixed: return .mixed
        case .on: return .on
        }
    }

    private static func root(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func dotImage(_ color: FinderTagColor) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color.nsColor]))
        let image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config)
        image?.isTemplate = false
        return image
    }
}
