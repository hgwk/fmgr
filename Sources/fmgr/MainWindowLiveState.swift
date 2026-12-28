import AppKit
import FmgrCore

extension MainWindowController {
    func scheduleLiveStatePublish() {
        guard isPrimary else { return }
        runtimeState.liveStateDebounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.publishLiveStateNow() }
        }
        runtimeState.liveStateDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    func publishLiveStateNow() {
        guard isPrimary else { return }
        runtimeState.liveStateDebounceWork?.cancel()
        runtimeState.liveStateDebounceWork = nil
        let ws = session.activeWorkspace
        let leftPath = session.activeTab(in: .left)?.currentPath
        let rightPath = ws.splitEnabled ? session.activeTab(in: .right)?.currentPath : nil
        let activePath = session.activeTab()?.currentPath
        let selectedPaths = dualPaneVC.activePaneVC.selectedEntries().map(\.path)
        let snapshot = LiveStateSnapshot(
            pid: ProcessInfo.processInfo.processIdentifier,
            workspaceIndex: session.activeWorkspaceIndex,
            workspaceName: ws.name,
            workspaceBadge: ws.displayBadge,
            splitEnabled: ws.splitEnabled,
            activePane: session.activePaneSide,
            leftPath: leftPath,
            rightPath: rightPath,
            activePath: activePath,
            selectedPaths: selectedPaths
        )
        try? LiveStateStore.save(snapshot)
    }

    @objc func copyAgentPathsAction(_ sender: Any?) {
        dualPaneVC.activePaneVC.copyAgentPaths()
    }

    @objc func selectLatestChangeAction(_ sender: Any?) {
        if dualPaneVC.activePaneVC.selectLatestChange() == nil {
            dualPaneVC.activePaneVC.showTransientStatus("No items in folder")
        }
    }

    @objc func toggleFoldSidecarsAction(_ sender: Any?) {
        session.toggleFoldSidecars()
    }

    @objc func toggleFoldOlderVersionsAction(_ sender: Any?) {
        session.toggleFoldOlderVersions()
    }

    @objc func setupAgentSkillAction(_ sender: Any?) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        do {
            let result = try FmgrSkillInstaller.setup()
            var lines: [String] = []
            if result.canonicalInstalled {
                lines.append("Installed stub:\n  \(result.canonicalURL.path)")
            }
            if !result.linkedURLs.isEmpty {
                lines.append("Linked agents:\n" + result.linkedURLs.map { "  \($0.path)" }.joined(separator: "\n"))
            }
            if !result.skippedAgents.isEmpty {
                lines.append("Skipped (agent folder not found): \(result.skippedAgents.joined(separator: ", "))")
            }
            if !result.warnings.isEmpty {
                lines.append("Warnings:\n" + result.warnings.map { "  \($0)" }.joined(separator: "\n"))
            }
            if !FmgrSkillInstaller.isCLIAvailableOnPATH() {
                lines.append("Note: `fmgr` is not on your PATH yet. Link /Applications/fmgr.app/Contents/MacOS/fmgr (or run `make install-cli`) so agents can invoke `fmgr skill show`.")
            }
            alert.messageText = result.canonicalInstalled ? "Agent Skill Installed" : "Agent Skill Setup Skipped"
            alert.informativeText = lines.joined(separator: "\n\n")
        } catch {
            alert.alertStyle = .warning
            alert.messageText = "Agent Skill Setup Failed"
            alert.informativeText = error.localizedDescription
        }
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
