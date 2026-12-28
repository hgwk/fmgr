import Testing
@testable import FmgrCore

@Suite("PaneProportionCalculator")
struct PaneProportionCalculatorTests {
    @Test("clamps 1:8:1 proportions cleanly across laptop, desktop, and ultrawide widths")
    func standardAndWideWidths() {
        let p1440 = PaneProportionCalculator.compute(windowWidth: 1440, sidebarVisible: true, inspectorVisible: true)
        #expect(p1440.sidebarWidth == 200)
        #expect(p1440.inspectorWidth == 286)
        #expect(p1440.mainWidth == 954)

        let p1600 = PaneProportionCalculator.compute(windowWidth: 1600, sidebarVisible: true, inspectorVisible: true)
        #expect(p1600.sidebarWidth == 200)
        #expect(p1600.inspectorWidth == 286)
        #expect(p1600.mainWidth == 1114)

        let p2560 = PaneProportionCalculator.compute(windowWidth: 2560, sidebarVisible: true, inspectorVisible: true)
        #expect(p2560.sidebarWidth == 256)
        #expect(p2560.inspectorWidth == 286)
        #expect(p2560.mainWidth == 2018)

        let p3200 = PaneProportionCalculator.compute(windowWidth: 3200, sidebarVisible: true, inspectorVisible: true)
        #expect(p3200.sidebarWidth == 314)
        #expect(p3200.inspectorWidth == 320)
        #expect(p3200.mainWidth == 2566)
    }

    @Test("preserves minimum main width and handles hidden or extreme narrow windows safely")
    func tightAndHiddenConfigurations() {
        let p900 = PaneProportionCalculator.compute(windowWidth: 900, sidebarVisible: true, inspectorVisible: true)
        #expect(p900.sidebarWidth == 200)
        #expect(p900.inspectorWidth == 286)
        #expect(p900.mainWidth == 414)

        let p780 = PaneProportionCalculator.compute(windowWidth: 780, sidebarVisible: true, inspectorVisible: true)
        #expect(p780.mainWidth == 360)
        #expect(p780.sidebarWidth + p780.mainWidth + p780.inspectorWidth == 780)
        #expect(p780.sidebarWidth > 0 && p780.inspectorWidth > 0)

        let p300 = PaneProportionCalculator.compute(windowWidth: 300, sidebarVisible: true, inspectorVisible: true)
        #expect(p300.sidebarWidth == 0 && p300.inspectorWidth == 0 && p300.mainWidth == 300)

        let noSidebar = PaneProportionCalculator.compute(windowWidth: 1440, sidebarVisible: false, inspectorVisible: true)
        #expect(noSidebar.sidebarWidth == 0 && noSidebar.inspectorWidth == 286 && noSidebar.mainWidth == 1154)

        let noInspector = PaneProportionCalculator.compute(windowWidth: 1440, sidebarVisible: true, inspectorVisible: false)
        #expect(noInspector.sidebarWidth == 200 && noInspector.inspectorWidth == 0 && noInspector.mainWidth == 1240)

        let mainOnly = PaneProportionCalculator.compute(windowWidth: 1440, sidebarVisible: false, inspectorVisible: false)
        #expect(mainOnly.sidebarWidth == 0 && mainOnly.inspectorWidth == 0 && mainOnly.mainWidth == 1440)
    }
}
