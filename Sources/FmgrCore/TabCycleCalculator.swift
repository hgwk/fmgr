import Foundation

/// Pure wrap-around index helper for cycling tabs strictly within a single pane.
public enum TabCycleCalculator {
    public static func cycledIndex(current: Int, count: Int, delta: Int) -> Int? {
        guard count > 1 else { return nil }
        let clampedCurrent = min(max(current, 0), count - 1)
        let step = delta % count
        return (clampedCurrent + step + count) % count
    }
}
