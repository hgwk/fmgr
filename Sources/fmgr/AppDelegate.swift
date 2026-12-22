import AppKit
import Darwin
import FmgrCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var session: SessionController!
    private var windowController: MainWindowController!
    private var remoteListener: RemoteCommandListener?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let store = SessionStore()
        session = SessionController(store: store)
        windowController = MainWindowController(session: session)
        windowController.wireStash()
        windowController.wireCompare()
        remoteListener = RemoteCommandListener(session: session, windowController: windowController)
        NSApp.mainMenu = MainMenu.build(target: windowController)
        MainMenu.updateWorkspaces(session: session, target: windowController)
        windowController.showWindow(nil)
        windowController.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        windowController.publishLiveStateNow()
        installSignalHandlers()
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
