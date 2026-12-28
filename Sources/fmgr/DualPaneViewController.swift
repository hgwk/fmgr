import AppKit
import FmgrCore

@MainActor
final class DualPaneViewController: NSViewController, NSSplitViewDelegate {
    private let session: SessionController
    private let splitView = SplitGutterView()
    let leftPaneVC: PaneViewController
    let rightPaneVC: PaneViewController
    let stashTray = StashTrayView()
    private var stashHeightConstraint: NSLayoutConstraint!
    private var isApplyingSplitState = false
    private var lastSplitEnabled: Bool?

    var onQuickLook: (([URL]) -> Void)?
    var onSelectionUpdated: (([URL]) -> Void)?
    var onPaneEntriesLoaded: (() -> Void)?
    var onRecordUndo: ((FileUndoAction) -> Void)?

    init(session: SessionController) {
        self.session = session
        self.leftPaneVC = PaneViewController(side: .left, session: session)
        self.rightPaneVC = PaneViewController(side: .right, session: session)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func loadView() {
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.delegate = self

        addChild(leftPaneVC)
        addChild(rightPaneVC)
        splitView.addArrangedSubview(leftPaneVC.view)
        if session.activeWorkspace.splitEnabled {
            splitView.addArrangedSubview(rightPaneVC.view)
        }
        splitView.translatesAutoresizingMaskIntoConstraints = false
        stashTray.isHidden = true
        stashHeightConstraint = stashTray.heightAnchor.constraint(equalToConstant: 0)

        let host = NSView()
        host.addSubview(splitView)
        host.addSubview(stashTray)
        NSLayoutConstraint.activate([
            splitView.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            splitView.topAnchor.constraint(equalTo: host.topAnchor),
            splitView.bottomAnchor.constraint(equalTo: stashTray.topAnchor),
            stashTray.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            stashTray.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            stashTray.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            stashHeightConstraint,
        ])
        view = host

        for pane in [leftPaneVC, rightPaneVC] {
            pane.onActivatePane = { [weak self] side in
                self?.session.setActivePane(side)
            }
            pane.onCloseSplit = { [weak self] in
                self?.session.setSplitEnabled(false)
            }
            pane.onFilesChanged = { [weak self] in
                self?.reloadAllVisiblePanes()
            }
            pane.onOpenInOtherPane = { [weak self] url in
                self?.openInOtherPane(url: url, from: pane.side)
            }
            pane.onCopyToOtherPane = { [weak self] urls in
                self?.copyToOtherPane(urls: urls, from: pane.side)
            }
            pane.onMoveToOtherPane = { [weak self] urls in
                self?.moveToOtherPane(urls: urls, from: pane.side)
            }
            pane.onQuickLook = { [weak self] urls in
                self?.onQuickLook?(urls)
            }
            pane.onSelectionUpdated = { [weak self] urls in
                guard let self, self.session.activePaneSide == pane.side else { return }
                self.onSelectionUpdated?(urls)
            }
            pane.onEntriesLoaded = { [weak self] in
                self?.onPaneEntriesLoaded?()
            }
        }
    }

    var activePaneVC: PaneViewController {
        session.activePaneSide == .left ? leftPaneVC : rightPaneVC
    }

    var otherPaneVC: PaneViewController {
        session.activePaneSide == .left ? rightPaneVC : leftPaneVC
    }

    func paneVC(for side: PaneSide) -> PaneViewController {
        side == .left ? leftPaneVC : rightPaneVC
    }

    func reloadAllVisiblePanes() {
        leftPaneVC.reloadCurrentDirectory(force: true)
        if session.activeWorkspace.splitEnabled {
            rightPaneVC.reloadCurrentDirectory(force: true)
        }
    }

    func setShowInlineColumnPreview(_ show: Bool) {
        leftPaneVC.setShowInlineColumnPreview(show)
        rightPaneVC.setShowInlineColumnPreview(show)
    }

    func resetSplitDividerToHalf() {
        guard session.activeWorkspace.splitEnabled else { return }
        isApplyingSplitState = true
        splitView.layoutSubtreeIfNeeded()
        let total = splitView.bounds.width
        if total > 200 {
            splitView.setPosition(total * 0.5, ofDividerAt: 0)
        }
        isApplyingSplitState = false
    }

    var isStashVisible: Bool { !stashTray.isHidden }

    func setStashVisible(_ visible: Bool) {
        stashTray.isHidden = !visible
        stashHeightConstraint.constant = visible ? StashTrayView.expandedHeight : 0
    }

    func syncFromSession(forceReload: Bool = false) {
        let ws = session.activeWorkspace
        isApplyingSplitState = true
        let hasRightPane = splitView.arrangedSubviews.contains { $0 === rightPaneVC.view }
        if ws.splitEnabled {
            if !hasRightPane {
                rightPaneVC.view.isHidden = false
                splitView.addArrangedSubview(rightPaneVC.view)
            }
            if lastSplitEnabled != true {
                splitView.layoutSubtreeIfNeeded()
                let total = splitView.bounds.width
                if total > 200 {
                    splitView.setPosition(total * ws.splitRatio, ofDividerAt: 0)
                }
            }
        } else if hasRightPane {
            // Removing the right pane from arrangedSubviews guarantees leftPaneVC fills 100% width with no phantom gap.
            splitView.removeArrangedSubview(rightPaneVC.view)
            rightPaneVC.view.removeFromSuperview()
            splitView.adjustSubviews()
        } else {
            splitView.adjustSubviews()
        }
        lastSplitEnabled = ws.splitEnabled
        isApplyingSplitState = false

        leftPaneVC.syncFromSession(forceReload: forceReload)
        if ws.splitEnabled {
            rightPaneVC.syncFromSession(forceReload: forceReload)
        }
    }

    func openInOtherPane(url: URL, from source: PaneSide? = nil) {
        let fromSide = source ?? session.activePaneSide
        let targetSide = fromSide.other
        let targetPath: String
        if LocalFileSystemEngine().directoryExists(at: url) {
            targetPath = url.path
        } else {
            targetPath = url.deletingLastPathComponent().path
        }
        session.setSplitEnabled(true)
        session.navigate(to: targetPath, in: targetSide)
        session.setActivePane(targetSide)
    }

    func copyToOtherPane(urls: [URL], from source: PaneSide? = nil) {
        guard !urls.isEmpty else { return }
        let fromSide = source ?? session.activePaneSide
        let targetSide = fromSide.other
        if !session.activeWorkspace.splitEnabled {
            session.setSplitEnabled(true)
        }
        guard let destPath = session.activeTab(in: targetSide)?.currentPath else { return }
        do {
            let copied = try FileOperations.copyItems(urls, toDirectory: URL(fileURLWithPath: destPath))
            if !copied.isEmpty { onRecordUndo?(.create(kind: .copy, items: copied)) }
            if let first = copied.first {
                session.setSelectedPath(first.path, in: targetSide)
            }
            paneVC(for: targetSide).reloadCurrentDirectory(force: true)
        } catch {
            FileActionPrompts.showError(title: "Copy Failed", message: error.localizedDescription)
        }
    }

    func moveToOtherPane(urls: [URL], from source: PaneSide? = nil) {
        guard !urls.isEmpty else { return }
        let fromSide = source ?? session.activePaneSide
        let targetSide = fromSide.other
        if !session.activeWorkspace.splitEnabled {
            session.setSplitEnabled(true)
        }
        guard let destPath = session.activeTab(in: targetSide)?.currentPath else { return }
        let normalizedDest = DirectoryHistory.normalize(destPath)
        let eligible = urls.filter { DirectoryHistory.normalize($0.deletingLastPathComponent().path) != normalizedDest }
        guard !eligible.isEmpty else {
            paneVC(for: fromSide).showTransientStatus("Already in target folder")
            return
        }
        do {
            let moved = try FileOperations.moveItemsWithRecords(eligible, toDirectory: URL(fileURLWithPath: destPath))
            if !moved.records.isEmpty { onRecordUndo?(.move(items: moved.records)) }
            if let first = moved.urls.first {
                session.setSelectedPath(first.path, in: targetSide)
            }
            paneVC(for: fromSide).reloadCurrentDirectory(force: true)
            paneVC(for: targetSide).reloadCurrentDirectory(force: true)
        } catch {
            FileActionPrompts.showError(title: "Move Failed", message: error.localizedDescription)
        }
    }

    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard !isApplyingSplitState, session.activeWorkspace.splitEnabled else { return }
        let total = splitView.bounds.width
        guard total > 200 else { return }
        let leftWidth = leftPaneVC.view.frame.width
        session.setSplitRatio(Double(leftWidth / total))
    }

    func splitView(_ splitView: NSSplitView, canCollapseSubview subview: NSView) -> Bool {
        subview === rightPaneVC.view
    }

    func splitView(_ splitView: NSSplitView, shouldHideDividerAt dividerIndex: Int) -> Bool {
        !session.activeWorkspace.splitEnabled
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        session.activeWorkspace.splitEnabled ? 300 : splitView.bounds.width
    }

    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat {
        session.activeWorkspace.splitEnabled ? max(300, splitView.bounds.width - 300) : splitView.bounds.width
    }
}

@MainActor
private final class SplitGutterView: NSSplitView {
    override var dividerColor: NSColor { .clear }
    override var dividerThickness: CGFloat { 10 }
    override func drawDivider(in rect: NSRect) {}
}
