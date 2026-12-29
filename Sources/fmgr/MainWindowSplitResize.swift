import AppKit
import FmgrCore

extension MainWindowController {
    func applySplitWindowResize(opening: Bool) {
        guard let window else { return }
        rootSplitVC.view.layoutSubtreeIfNeeded()
        let frame = window.frame
        let currentMainWidth = Double(dualPaneVC.view.frame.width)
        let chromeWidth = max(0, Double(frame.width) - currentMainWidth)
        let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? frame
        let winMetrics = RectMetrics(
            x: Double(frame.origin.x),
            y: Double(frame.origin.y),
            width: Double(frame.width),
            height: Double(frame.height)
        )
        let visMetrics = RectMetrics(
            x: Double(visible.origin.x),
            y: Double(visible.origin.y),
            width: Double(visible.width),
            height: Double(visible.height)
        )

        let target: RectMetrics
        if opening {
            let result = SplitResizeCalculator.openingSplit(
                windowFrame: winMetrics,
                visibleFrame: visMetrics,
                currentMainWidth: currentMainWidth,
                chromeWidth: chromeWidth
            )
            savedSinglePaneMainWidth = result.savedSingleMainWidth
            mainSplitItem.minimumThickness = CGFloat(result.minMainThickness)
            target = result.frame
        } else {
            let activePaneWidth = Double(dualPaneVC.activePaneVC.view.frame.width)
            // Lower minimumThickness before shrinking so NSSplitView constraints never block the resize.
            mainSplitItem.minimumThickness = CGFloat(SplitResizeCalculator.minSingleMainWidth)
            target = SplitResizeCalculator.closingSplit(
                windowFrame: winMetrics,
                visibleFrame: visMetrics,
                currentMainWidth: currentMainWidth,
                savedSingleMainWidth: savedSinglePaneMainWidth,
                activePaneWidth: activePaneWidth > 0 ? activePaneWidth : nil,
                chromeWidth: chromeWidth
            )
            savedSinglePaneMainWidth = nil
        }
        window.setFrame(
            NSRect(x: target.x, y: target.y, width: target.width, height: target.height),
            display: true,
            animate: false
        )
        persistWindowFrame()
    }

    func ensureWindowWideEnoughForLayout() {
        guard let window else { return }
        rootSplitVC.view.layoutSubtreeIfNeeded()
        let minMain = session.activeWorkspace.splitEnabled
            ? SplitResizeCalculator.minDualMainWidth
            : SplitResizeCalculator.minSingleMainWidth
        let frame = window.frame
        let chromeWidth = max(0, Double(frame.width - dualPaneVC.view.frame.width))
        let visible = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? frame
        let maxAvailMain = max(SplitResizeCalculator.minSingleMainWidth, Double(visible.width) - chromeWidth)
        mainSplitItem.minimumThickness = CGFloat(min(minMain, maxAvailMain))

        let desiredMain = session.activeWorkspace.splitEnabled ? max(minMain, 640) : 420
        let requiredWidth = min(Double(visible.width), chromeWidth + min(desiredMain, maxAvailMain))
        guard Double(frame.width) < requiredWidth else { return }
        var next = frame
        next.size.width = CGFloat(requiredWidth)
        if next.maxX > visible.maxX {
            next.origin.x = max(visible.minX, visible.maxX - next.size.width)
        }
        window.setFrame(next, display: true, animate: false)
        persistWindowFrame()
    }

    /// Forgets custom widths and stores the `1:8:1` ones, including for a panel that is currently hidden.
    func applyDefaultPaneProportions(resetSplitRatio: Bool) {
        window?.contentView?.layoutSubtreeIfNeeded()
        let defaults = PaneProportionCalculator.compute(
            windowWidth: Double(rootSplitVC.splitView.bounds.width),
            sidebarVisible: true,
            inspectorVisible: true
        )
        session.setPanelWidths(sidebar: defaults.sidebarWidth, inspector: defaults.inspectorWidth)
        applyPanelWidths()
        if resetSplitRatio { dualPaneVC.resetSplitRatio() }
    }

    /// Returns one panel to its `1:8:1` width and leaves the other panel alone.
    func resetPanelWidth(atDivider index: Int) {
        let splitView = rootSplitVC.splitView
        let defaults = PaneProportionCalculator.compute(
            windowWidth: Double(splitView.bounds.width),
            sidebarVisible: true,
            inspectorVisible: true
        )
        // Secondary windows keep the width in memory only; their session never writes to disk.
        if index == 0, !sidebarSplitItem.isCollapsed,
           let width = PaneProportionCalculator.validSidebarWidth(defaults.sidebarWidth) {
            session.setPanelWidths(sidebar: width)
            splitView.setPosition(CGFloat(width), ofDividerAt: 0)
        } else if index == 1, !inspectorSplitItem.isCollapsed,
                  let width = PaneProportionCalculator.validInspectorWidth(defaults.inspectorWidth) {
            session.setPanelWidths(inspector: width)
            splitView.setPosition(splitView.bounds.width - CGFloat(width) - splitView.dividerThickness, ofDividerAt: 1)
        }
    }

    /// Applies saved widths, or `1:8:1` for any width that was never saved.
    func applyPanelWidths() {
        window?.contentView?.layoutSubtreeIfNeeded()
        let splitView = rootSplitVC.splitView
        let sidebarVisible = !sidebarSplitItem.isCollapsed
        let inspectorVisible = !inspectorSplitItem.isCollapsed
        let divider = Double(splitView.dividerThickness)
        let dividers = (sidebarVisible ? divider : 0) + (inspectorVisible ? divider : 0)
        let widths = PaneProportionCalculator.resolvePanelWidths(
            savedSidebar: session.snapshot.sidebarWidth,
            savedInspector: session.snapshot.inspectorWidth,
            availableWidth: Double(splitView.bounds.width) - dividers,
            sidebarVisible: sidebarVisible,
            inspectorVisible: inspectorVisible,
            mainFloor: Double(mainSplitItem.minimumThickness)
        )
        if sidebarVisible {
            splitView.setPosition(CGFloat(widths.sidebar), ofDividerAt: 0)
        }
        if inspectorVisible {
            splitView.setPosition(splitView.bounds.width - CGFloat(widths.inspector + divider), ofDividerAt: 1)
        }
        lastPanelWidths = currentPanelWidths()
    }

    /// A panel that was hidden at launch has no applied width yet, so size it when it appears.
    func restorePanelWidthsIfShown() {
        guard let last = lastPanelWidths else { return }
        let sidebarShown = last.sidebar == nil && !sidebarSplitItem.isCollapsed
        let inspectorShown = last.inspector == nil && !inspectorSplitItem.isCollapsed
        if sidebarShown || inspectorShown { applyPanelWidths() }
    }

    /// Saves only widths the user changed by dragging a divider. `NSSplitViewDividerIndex` cannot tell drags
    /// apart: since macOS 12 it is also present for programmatic layout and window resizes.
    @objc func panelSplitDidResize(_ notification: Notification) {
        guard let last = lastPanelWidths, let window else { return }
        let current = currentPanelWidths()
        let event = NSApp.currentEvent
        let isDividerDrag = event?.type == .leftMouseDragged && event?.window === window && !window.inLiveResize
        guard isDividerDrag else {
            // Leave a newly shown panel as `nil` here so `restorePanelWidthsIfShown` still sees it appear.
            lastPanelWidths = PanelWidths(
                sidebar: last.sidebar == nil ? nil : current.sidebar,
                inspector: last.inspector == nil ? nil : current.inspector
            )
            return
        }
        lastPanelWidths = current
        // In secondary windows this updates only the in-memory session, which never writes to disk.
        session.setPanelWidths(
            sidebar: current.sidebar != last.sidebar ? current.sidebar : nil,
            inspector: current.inspector != last.inspector ? current.inspector : nil
        )
    }

    private func currentPanelWidths() -> PanelWidths {
        PanelWidths(
            sidebar: sidebarSplitItem.isCollapsed ? nil : Double(sidebarVC.view.frame.width),
            inspector: inspectorSplitItem.isCollapsed ? nil : Double(inspectorVC.view.frame.width)
        )
    }
}

/// Visible panel widths; `nil` means the panel is hidden.
struct PanelWidths: Equatable {
    var sidebar: Double?
    var inspector: Double?
}
