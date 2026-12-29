import AppKit
import FmgrCore
import UniformTypeIdentifiers

/// Builds the item context menu's "Open With" entry. App lookup is deferred until the submenu opens.
@MainActor
enum OpenWithMenuBuilder {
    static func menuItem(for urls: [URL]) -> NSMenuItem {
        let item = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
        item.image = MenuActionItem.symbolImage("arrow.up.forward.app")
        item.submenu = OpenWithMenu(urls: urls)
        return item
    }

    /// Apps that can open every URL, plus the default app when all URLs agree on one.
    static func applications(for urls: [URL]) -> (defaultApp: URL?, others: [URL]) {
        let samples = representatives(of: urls)
        guard let first = samples.first else { return (nil, []) }
        let workspace = NSWorkspace.shared

        var shared = uniqueApps(workspace.urlsForApplications(toOpen: first))
        for url in samples.dropFirst() where !shared.isEmpty {
            let paths = Set(workspace.urlsForApplications(toOpen: url).map(appKey))
            shared.removeAll { !paths.contains(appKey($0)) }
        }

        let defaults = samples.map { workspace.urlForApplication(toOpen: $0) }
        var defaultApp: URL?
        if let candidate = defaults[0], defaults.allSatisfy({ $0.map(appKey) == appKey(candidate) }) {
            defaultApp = candidate
        }
        let others = shared
            .filter { app in defaultApp.map { appKey($0) != appKey(app) } ?? true }
            .sorted { displayName(of: $0).localizedStandardCompare(displayName(of: $1)) == .orderedAscending }
        return (defaultApp, others)
    }

    static func displayName(of app: URL) -> String {
        let name = FileManager.default.displayName(atPath: app.path)
        return name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    static func open(_ urls: [URL], with app: URL) {
        let appName = displayName(of: app)
        // AppKit calls this handler off the main thread, so it must not inherit MainActor isolation.
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { @Sendable _, error in
            guard let message = error?.localizedDescription else { return }
            Task { @MainActor in
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Could Not Open with \(appName)"
                alert.informativeText = message
                alert.runModal()
            }
        }
    }

    static func chooseApplication(for urls: [URL]) {
        let panel = NSOpenPanel()
        panel.title = "Choose an Application"
        panel.prompt = "Open"
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let app = panel.url else { return }
        open(urls, with: app)
    }

    /// Files sharing an extension resolve to the same apps, so large selections need one lookup per type.
    private static func representatives(of urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { url in
            let ext = url.pathExtension.lowercased()
            let key = ext.isEmpty || url.hasDirectoryPath ? "path:\(url.path)" : "ext:\(ext)"
            return seen.insert(key).inserted
        }
    }

    private static func uniqueApps(_ apps: [URL]) -> [URL] {
        var seen = Set<String>()
        return apps.filter { seen.insert(appKey($0)).inserted }
    }

    private static func appKey(_ app: URL) -> String {
        app.standardizedFileURL.path
    }
}

/// Submenu that is its own (weakly held) delegate, so it is freed together with the context menu.
@MainActor
private final class OpenWithMenu: NSMenu, NSMenuDelegate {
    private let urls: [URL]
    private var isPopulated = false

    init(urls: [URL]) {
        self.urls = urls
        super.init(title: "Open With")
        delegate = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard !isPopulated else { return }
        isPopulated = true

        let urls = urls
        let apps = OpenWithMenuBuilder.applications(for: urls)
        let allApps = (apps.defaultApp.map { [$0] } ?? []) + apps.others
        let nameCounts = Dictionary(allApps.map { (OpenWithMenuBuilder.displayName(of: $0), 1) }, uniquingKeysWith: +)

        func addApp(_ app: URL, suffix: String = "") {
            var title = OpenWithMenuBuilder.displayName(of: app)
            if nameCounts[title, default: 0] > 1,
               let version = Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                title += " (\(version))"
            }
            let item = MenuActionItem(title: title + suffix) { OpenWithMenuBuilder.open(urls, with: app) }
            item.image = IconCache.shared.icon(forPath: app.path, size: 16)
            item.toolTip = app.path
            addItem(item)
        }

        if let defaultApp = apps.defaultApp {
            addApp(defaultApp, suffix: " (default)")
            addItem(.separator())
        }
        apps.others.forEach { addApp($0) }
        if !apps.others.isEmpty { addItem(.separator()) }
        addItem(MenuActionItem(title: "Other…") { OpenWithMenuBuilder.chooseApplication(for: urls) })
    }
}
