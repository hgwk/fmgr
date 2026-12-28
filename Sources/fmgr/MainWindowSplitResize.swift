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

    func applyDefaultPaneProportions(resetSplitRatio: Bool) {
        guard let window else { return }
        let width = Double(window.contentView?.bounds.width ?? window.frame.width)
        let sidebarVisible = !sidebarSplitItem.isCollapsed
        let inspectorVisible = !inspectorSplitItem.isCollapsed
        let props = PaneProportionCalculator.compute(
            windowWidth: width,
            sidebarVisible: sidebarVisible,
            inspectorVisible: inspectorVisible
        )
        rootSplitVC.view.layoutSubtreeIfNeeded()
        if sidebarVisible {
            rootSplitVC.splitView.setPosition(CGFloat(props.sidebarWidth), ofDividerAt: 0)
        }
        if inspectorVisible {
            rootSplitVC.splitView.setPosition(CGFloat(width - props.inspectorWidth), ofDividerAt: 1)
        }
        if resetSplitRatio && session.activeWorkspace.splitEnabled {
            session.setSplitRatio(0.5)
            dualPaneVC.resetSplitDividerToHalf()
        }
    }
}
