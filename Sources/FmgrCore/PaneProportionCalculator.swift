import Foundation

/// Computes clamped default `1:8:1` pane widths (`10%` sidebar, `10%` inspector, remainder main).
public enum PaneProportionCalculator {
    public static let minSidebarWidth: Double = 200
    public static let maxSidebarWidth: Double = 314
    public static let minInspectorWidth: Double = 286
    public static let maxInspectorWidth: Double = 394
    public static let minMainWidth: Double = SplitResizeCalculator.minSingleMainWidth
    public static let sideProportion: Double = 0.10

    public static func compute(
        windowWidth: Double,
        sidebarVisible: Bool,
        inspectorVisible: Bool
    ) -> (sidebarWidth: Double, mainWidth: Double, inspectorWidth: Double) {
        let safeWidth = max(0, windowWidth)
        var sidebar = sidebarVisible ? clamp((safeWidth * sideProportion).rounded(), min: minSidebarWidth, max: maxSidebarWidth) : 0
        var inspector = inspectorVisible ? clamp((safeWidth * sideProportion).rounded(), min: minInspectorWidth, max: maxInspectorWidth) : 0

        let maxPanels = max(0, safeWidth - minMainWidth)
        let panelSum = sidebar + inspector
        if panelSum > maxPanels {
            if maxPanels <= 0 {
                sidebar = 0
                inspector = 0
            } else {
                let scale = maxPanels / panelSum
                sidebar = sidebarVisible ? (sidebar * scale).rounded() : 0
                inspector = inspectorVisible ? max(0, maxPanels - sidebar) : 0
            }
        }
        let main = max(0, safeWidth - sidebar - inspector)
        return (sidebarWidth: sidebar, mainWidth: main, inspectorWidth: inspector)
    }

    private static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.min(Swift.max(value, lower), upper)
    }
}
