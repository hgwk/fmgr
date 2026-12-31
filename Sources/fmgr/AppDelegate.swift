import AppKit
import Darwin
import FmgrCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var session: SessionController!
    private var windowController: MainWindowController!
    private var additionalWindows: [MainWindowController] = []
    private var remoteListener: RemoteCommandListener?
    private var signalSources: [DispatchSourceSignal] = []
    private var isAwaitingTerminateReply = false
    private var shouldTerminateWhenIdle = false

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
        installStopTransferMenuItem()
        FileTransferCenter.shared.onIdle = { [weak self] in self?.fileTransfersDidBecomeIdle() }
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

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let transfers = FileTransferCenter.shared
        guard transfers.activeCount > 0 else { return .terminateNow }
        // The first request is still waiting for its reply.
        guard !isAwaitingTerminateReply else { return .terminateCancel }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "File operation in progress"
        alert.informativeText = transfers.canCancel
            ? "fmgr can quit when the operation completes. Quit Anyway stops copying to other disks, finishes any other current item, skips the rest of cancellable transfers, and then quits."
            : "fmgr is finishing an uninterruptible file operation and will quit as soon as it completes."
        alert.addButton(withTitle: "Wait for Completion")
        alert.addButton(withTitle: "Quit Anyway")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        guard response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else { return .terminateCancel }
        if response == .alertSecondButtonReturn { transfers.cancelActiveTransfer() }
        // Transfers can finish while the alert is open.
        guard transfers.activeCount > 0 else { return .terminateNow }
        isAwaitingTerminateReply = true
        return .terminateLater
    }

    private func fileTransfersDidBecomeIdle() {
        if isAwaitingTerminateReply {
            isAwaitingTerminateReply = false
            NSApp.reply(toApplicationShouldTerminate: true)
        } else if shouldTerminateWhenIdle {
            NSApp.terminate(nil)
        }
    }

    private func installStopTransferMenuItem() {
        guard let fileMenu = NSApp.mainMenu?.items.compactMap(\.submenu).first(where: { $0.title == "File" }) else { return }
        let item = NSMenuItem(title: "Stop File Transfer", action: #selector(stopFileTransferAction(_:)), keyEquivalent: ".")
        item.target = self
        let moveIndex = fileMenu.indexOfItem(withTarget: nil, andAction: #selector(MainWindowController.moveToOtherPaneAction(_:)))
        fileMenu.insertItem(item, at: moveIndex >= 0 ? moveIndex + 1 : fileMenu.numberOfItems)
    }

    @objc private func stopFileTransferAction(_ sender: Any?) {
        FileTransferCenter.shared.cancelActiveTransfer()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard menuItem.action == #selector(stopFileTransferAction(_:)) else { return true }
        return FileTransferCenter.shared.canCancel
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
                    // A signal has no user to ask, so finish active transfers first and then quit.
                    if FileTransferCenter.shared.activeCount > 0 {
                        self?.shouldTerminateWhenIdle = true
                    } else {
                        NSApp.terminate(nil)
                    }
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
