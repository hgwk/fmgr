import Foundation
import Testing
@testable import FmgrCore

@Suite("Pane width persistence")
struct PaneWidthPersistenceTests {
    private typealias Calc = PaneProportionCalculator

    private func snapshot(sidebar: Double? = nil, inspector: Double? = nil) -> SessionSnapshot {
        var snapshot = SessionController.defaultSnapshot(homePath: "/tmp")
        snapshot.sidebarWidth = sidebar
        snapshot.inspectorWidth = inspector
        return snapshot
    }

    @Test("legacy JSON without widths decodes as nil")
    func legacyDecode() throws {
        let data = try JSONEncoder().encode(snapshot(sidebar: 250, inspector: 300))
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json.removeValue(forKey: "sidebarWidth") != nil)
        #expect(json.removeValue(forKey: "inspectorWidth") != nil)
        let decoded = try JSONDecoder().decode(SessionSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.sidebarWidth == nil)
        #expect(decoded.inspectorWidth == nil)
    }

    @Test("round trip preserves widths")
    func roundTrip() throws {
        let original = snapshot(sidebar: 256, inspector: 312.5)
        let decoded = try JSONDecoder().decode(SessionSnapshot.self, from: JSONEncoder().encode(original))
        #expect(decoded.sidebarWidth == 256)
        #expect(decoded.inspectorWidth == 312.5)
    }

    @MainActor
    @Test("setter clamps, ignores invalid values, and updates each panel independently")
    func setterClamps() {
        let session = SessionController(snapshot: snapshot())
        session.setPanelWidths(sidebar: 250)
        #expect(session.snapshot.sidebarWidth == 250)
        #expect(session.snapshot.inspectorWidth == nil)
        for invalid in [Double.nan, .infinity, -.infinity, 0, -40] {
            session.setPanelWidths(sidebar: invalid, inspector: invalid)
        }
        #expect(session.snapshot.sidebarWidth == 250)
        #expect(session.snapshot.inspectorWidth == nil)
        session.setPanelWidths(sidebar: 10, inspector: 9000)
        #expect(session.snapshot.sidebarWidth == Calc.minSidebarWidth)
        #expect(session.snapshot.inspectorWidth == Calc.maxInspectorWidth)
    }

    @Test("each unset or invalid width falls back to 1:8:1 on its own")
    func fallback() {
        let unset = Calc.resolvePanelWidths(savedSidebar: nil, savedInspector: nil, availableWidth: 3000, sidebarVisible: true, inspectorVisible: true)
        #expect(unset.sidebar == 300)
        #expect(unset.inspector == 300)
        let mixed = Calc.resolvePanelWidths(savedSidebar: 210, savedInspector: .nan, availableWidth: 3000, sidebarVisible: true, inspectorVisible: true)
        #expect(mixed.sidebar == 210)
        #expect(mixed.inspector == 300)
        let hidden = Calc.resolvePanelWidths(savedSidebar: 210, savedInspector: 390, availableWidth: 3000, sidebarVisible: false, inspectorVisible: true)
        #expect(hidden.sidebar == 0)
        #expect(hidden.inspector == 390)
    }

    @Test("wide saved panels shrink to keep the main floor", arguments: [360.0, 600.0])
    func mainFloor(floor: Double) {
        for width in [500.0, 846, 900, 1000, 1086, 1200, 2560] {
            let panels = Calc.resolvePanelWidths(
                savedSidebar: 314, savedInspector: 394, availableWidth: width,
                sidebarVisible: true, inspectorVisible: true, mainFloor: floor
            )
            #expect(panels.sidebar >= 0 && panels.inspector >= 0)
            #expect(width - panels.sidebar - panels.inspector >= min(width, floor) - 0.001)
            if width >= floor + Calc.minSidebarWidth + Calc.minInspectorWidth {
                #expect(panels.sidebar >= Calc.minSidebarWidth - 0.001)
                #expect(panels.inspector >= Calc.minInspectorWidth - 0.001)
            }
        }
    }
}
