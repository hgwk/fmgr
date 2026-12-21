import Foundation

public struct RectMetrics: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

public enum SplitResizeCalculator {
    public static let minSingleMainWidth: Double = 360
    public static let fallbackSingleMainWidth: Double = 460
    public static let minDualMainWidth: Double = 600
    public static let idealDualMainFloor: Double = 760

    public struct OpenResult: Equatable, Sendable {
        public let frame: RectMetrics
        public let savedSingleMainWidth: Double
        public let minMainThickness: Double
    }

    public static func openingSplit(
        windowFrame: RectMetrics,
        visibleFrame: RectMetrics,
        currentMainWidth: Double,
        chromeWidth: Double,
        minWindowHeight: Double = 480
    ) -> OpenResult {
        let savedSingle = max(minSingleMainWidth, currentMainWidth)
        let safeChrome = max(0, chromeWidth)
        let maxAvailableMain = max(minSingleMainWidth, visibleFrame.width - safeChrome)
        // Expand comfortably so the original pane stays readable alongside the second pane.
        let desiredMain = max(idealDualMainFloor, (savedSingle * 1.8).rounded())
        let targetMain = min(desiredMain, maxAvailableMain)
        let targetWindowWidth = min(visibleFrame.width, safeChrome + targetMain)
        let minMain = min(minDualMainWidth, maxAvailableMain)
        let frame = anchoredTopLeftFrame(
            windowFrame: windowFrame,
            visibleFrame: visibleFrame,
            targetWidth: targetWindowWidth,
            minHeight: minWindowHeight
        )
        return OpenResult(frame: frame, savedSingleMainWidth: savedSingle, minMainThickness: minMain)
    }

    public static func closingSplit(
        windowFrame: RectMetrics,
        visibleFrame: RectMetrics,
        currentMainWidth: Double,
        savedSingleMainWidth: Double?,
        activePaneWidth: Double?,
        chromeWidth: Double,
        minWindowHeight: Double = 480
    ) -> RectMetrics {
        let safeChrome = max(0, chromeWidth)
        let maxAvailableMain = max(minSingleMainWidth, visibleFrame.width - safeChrome)
        let rawTarget: Double
        if let savedSingleMainWidth {
            rawTarget = savedSingleMainWidth
        } else if let activePaneWidth {
            rawTarget = max(fallbackSingleMainWidth, activePaneWidth)
        } else {
            rawTarget = max(fallbackSingleMainWidth, (currentMainWidth * 0.55).rounded())
        }
        let targetMain = min(max(rawTarget, minSingleMainWidth), maxAvailableMain)
        let targetWindowWidth = min(visibleFrame.width, safeChrome + targetMain)
        return anchoredTopLeftFrame(
            windowFrame: windowFrame,
            visibleFrame: visibleFrame,
            targetWidth: targetWindowWidth,
            minHeight: minWindowHeight
        )
    }

    private static func anchoredTopLeftFrame(
        windowFrame: RectMetrics,
        visibleFrame: RectMetrics,
        targetWidth: Double,
        minHeight: Double
    ) -> RectMetrics {
        let width = min(targetWidth, visibleFrame.width)
        let height = min(max(windowFrame.height, minHeight), visibleFrame.height)
        let top = min(windowFrame.maxY, visibleFrame.maxY)
        var x = windowFrame.x
        if x + width > visibleFrame.maxX {
            x = visibleFrame.maxX - width
        }
        if x < visibleFrame.x {
            x = visibleFrame.x
        }
        var y = top - height
        if y < visibleFrame.y {
            y = visibleFrame.y
        }
        return RectMetrics(x: x, y: y, width: width, height: height)
    }
}
