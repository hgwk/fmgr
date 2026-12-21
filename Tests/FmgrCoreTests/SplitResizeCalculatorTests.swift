import Foundation
import Testing
@testable import FmgrCore

struct SplitResizeCalculatorTests {
    private let screen = RectMetrics(x: 0, y: 0, width: 1440, height: 875)

    @Test func openingSplitExpandsAndShiftsLeftToStayOnScreen() {
        let window = RectMetrics(x: 200, y: 100, width: 960, height: 740)
        let result = SplitResizeCalculator.openingSplit(
            windowFrame: window,
            visibleFrame: screen,
            currentMainWidth: 500,
            chromeWidth: 460
        )
        #expect(result.savedSingleMainWidth == 500)
        #expect(result.minMainThickness == 600)
        #expect(result.frame.width == 1360) // 460 + round(500 * 1.8)
        #expect(result.frame.x == 80) // shifted left from 200 so maxX == 1440
        #expect(result.frame.maxY == 840) // top anchored
    }

    @Test func openingSplitUsesFloorAndClampsToNarrowScreen() {
        let smallScreen = RectMetrics(x: 0, y: 0, width: 1024, height: 720)
        let window = RectMetrics(x: 100, y: 40, width: 820, height: 640)
        let result = SplitResizeCalculator.openingSplit(
            windowFrame: window,
            visibleFrame: smallScreen,
            currentMainWidth: 380,
            chromeWidth: 440
        )
        // maxAvailableMain = 584, below 600 so minMainThickness clamps safely
        #expect(result.minMainThickness == 584)
        #expect(result.frame.width == 1024)
        #expect(result.frame.x == 0)
        #expect(result.frame.maxY == 680)
    }

    @Test func closingSplitRestoresSavedMainWidthAndKeepsTopLeft() {
        let expanded = RectMetrics(x: 80, y: 100, width: 1360, height: 740)
        let closed = SplitResizeCalculator.closingSplit(
            windowFrame: expanded,
            visibleFrame: screen,
            currentMainWidth: 900,
            savedSingleMainWidth: 500,
            activePaneWidth: 450,
            chromeWidth: 460
        )
        #expect(closed.width == 960) // 460 + 500
        #expect(closed.x == 80)
        #expect(closed.maxY == 840)
    }

    @Test func closingSplitFallsBackToActivePaneWidthAfterRelaunch() {
        let expanded = RectMetrics(x: 40, y: 80, width: 1380, height: 740)
        let closed = SplitResizeCalculator.closingSplit(
            windowFrame: expanded,
            visibleFrame: screen,
            currentMainWidth: 920,
            savedSingleMainWidth: nil,
            activePaneWidth: 520,
            chromeWidth: 460
        )
        #expect(closed.width == 980) // 460 + 520
        #expect(closed.x == 40)
        #expect(closed.maxY == 820)
    }

    @Test func closingSplitRespectsMinimumFallbackWhenSavedIsNil() {
        let expanded = RectMetrics(x: 40, y: 80, width: 1100, height: 740)
        let closed = SplitResizeCalculator.closingSplit(
            windowFrame: expanded,
            visibleFrame: screen,
            currentMainWidth: 640,
            savedSingleMainWidth: nil,
            activePaneWidth: 320,
            chromeWidth: 460
        )
        #expect(closed.width == 920) // 460 + fallback 460
        #expect(closed.x == 40)
    }
}
