import Testing
@testable import FmgrCore

@Suite("TabCycleCalculator")
struct TabCycleCalculatorTests {
    @Test("returns nil when fewer than two tabs exist")
    func singleOrEmptyPane() {
        #expect(TabCycleCalculator.cycledIndex(current: 0, count: 0, delta: 1) == nil)
        #expect(TabCycleCalculator.cycledIndex(current: 0, count: 1, delta: 1) == nil)
        #expect(TabCycleCalculator.cycledIndex(current: 0, count: 1, delta: -1) == nil)
    }

    @Test("wraps forward and backward and clamps out-of-bounds current index")
    func wrapAroundAndClamping() {
        #expect(TabCycleCalculator.cycledIndex(current: 0, count: 3, delta: 1) == 1)
        #expect(TabCycleCalculator.cycledIndex(current: 2, count: 3, delta: 1) == 0)
        #expect(TabCycleCalculator.cycledIndex(current: 0, count: 3, delta: -1) == 2)
        #expect(TabCycleCalculator.cycledIndex(current: 1, count: 3, delta: -1) == 0)
        #expect(TabCycleCalculator.cycledIndex(current: -5, count: 3, delta: -1) == 2)
        #expect(TabCycleCalculator.cycledIndex(current: 99, count: 3, delta: 1) == 0)
    }
}
