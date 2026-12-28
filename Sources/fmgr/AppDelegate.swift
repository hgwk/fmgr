import AppKit
import Darwin
import FmgrCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var session: SessionController!
    private var windowController: MainWindowController!
    private var additionalWindows: [MainWindowController] = []
    private var remoteListener: RemoteCommandListener?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        switch ProcessInfo.processInfo.environment["FMGR_APPEARANCE"]?.lowercased() {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        let store = SessionStore()
        session = SessionController(store: store)
        windowController = MainWindowController(session: session, isPrimary: true)
        windowController.loadPersistedTrashUndo(
            store: FileUndoHistoryStore(fileURL: FileUndoHistoryStore.fileURL(alongside: store.fileURL))
        )
        windowController.wireStash()
        windowController.wireCompare()
        windowController.onNewWindow = { [weak self] source in
            self?.openNewWindow(from: source)
        }
        remoteListener = RemoteCommandListener(session: session, windowController: windowController)
        NSApp.mainMenu = MainMenu.build()
        MainMenu.updateWorkspaces(session: session)
        windowController.showWindow(nil)
        windowController.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        windowController.publishLiveStateNow()
        installSignalHandlers()
    }

    @objc func newWindowAction(_ sender: Any?) {
        openNewWindow(from: windowController)
    }

    func openNewWindow(from source: MainWindowController) {
        let secondarySession = source.session.makeDetachedCopy()
        let controller = MainWindowController(session: secondarySession, isPrimary: false)
        controller.wireStash()
        controller.wireCompare()
        controller.onNewWindow = { [weak self] win in self?.openNewWindow(from: win) }
        controller.onWindowClosed = { [weak self] closed in
            self?.additionalWindows.removeAll { $0 === closed }
        }
        if let srcWin = source.window, let newWin = controller.window {
            let screen = (srcWin.screen ?? NSScreen.main)?.visibleFrame
            var frame = srcWin.frame
            frame.origin.x += 28
            frame.origin.y -= 28
            if let screen {
                if frame.maxX > screen.maxX { frame.origin.x = screen.minX + 24 }
                if frame.minY < screen.minY { frame.origin.y = screen.maxY - frame.height - 24 }
            }
            newWin.setFrame(frame, display: false)
        }
        additionalWindows.append(controller)
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        MainMenu.updateWorkspaces(session: secondarySession)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            windowController?.showWindow(nil)
            windowController?.window?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        remoteListener?.stop()
        LiveStateStore.removeIfOwned(by: ProcessInfo.processInfo.processIdentifier)
        windowController?.persistWindowFrame()
        session?.saveNow()
    }

    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.windowController?.persistWindowFrame()
                    self?.session?.saveNow()
                    NSApp.terminate(nil)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
