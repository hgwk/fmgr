import Foundation
import Testing
@testable import FmgrCore

@Suite("MarqueeSelectionCalculator")
struct MarqueeSelectionCalculatorTests {
    typealias Calc = MarqueeSelectionCalculator

    /// Ten 28pt rows.
    private let rows = (0..<10).map { (index: $0, frame: CGRect(x: 0, y: CGFloat($0) * 28, width: 400, height: 28)) }

    @Test("Any drag direction gives the same rect")
    func reverseDrag() {
        let a = CGPoint(x: 10, y: 20), b = CGPoint(x: 110, y: 90)
        let expected = CGRect(x: 10, y: 20, width: 100, height: 70)
        #expect(Calc.rect(from: a, to: b) == expected)
        #expect(Calc.rect(from: b, to: a) == expected)
        #expect(Calc.rect(from: CGPoint(x: 110, y: 20), to: CGPoint(x: 10, y: 90)) == expected)
        #expect(Calc.rect(from: CGPoint(x: 5, y: 5), to: CGPoint(x: -15, y: -25)) == CGRect(x: -15, y: -25, width: 20, height: 30))
    }

    @Test("A straight horizontal drag still hits its row")
    func flatDrag() {
        let rect = Calc.rect(from: CGPoint(x: 300, y: 40), to: CGPoint(x: 200, y: 40))
        #expect(Calc.hits(in: rect, candidates: rows) == [1])
    }

    @Test("Only movement of 4pt or more counts as a drag")
    func threshold() {
        #expect(!Calc.exceedsThreshold(from: .zero, to: CGPoint(x: 2, y: 2)))
        #expect(Calc.exceedsThreshold(from: .zero, to: CGPoint(x: 0, y: -4)))
    }

    @Test("A drag over empty space clears the selection, or keeps it with a modifier")
    func emptyDrag() {
        let hits = Calc.hits(in: CGRect(x: 0, y: 300, width: 50, height: 50), candidates: rows)
        #expect(hits.isEmpty)
        #expect(Calc.selection(initial: [1, 2], hits: hits, isToggling: false).isEmpty)
        #expect(Calc.selection(initial: [1, 2], hits: hits, isToggling: true) == [1, 2])
    }

    @Test("Without a modifier the hits replace the selection")
    func replace() {
        let hits = Calc.hits(in: CGRect(x: 200, y: 30, width: 10, height: 60), candidates: rows)
        #expect(hits == [1, 2, 3])
        #expect(Calc.selection(initial: [0, 9], hits: hits, isToggling: false) == [1, 2, 3])
    }

    @Test("With a modifier hits flip against the selection from before the drag")
    func toggle() {
        #expect(Calc.selection(initial: [1, 5], hits: [1, 2, 3], isToggling: true) == [2, 3, 5])
        // Shrinking the box brings the original state back.
        #expect(Calc.selection(initial: [1, 5], hits: [2], isToggling: true) == [1, 2, 5])
        #expect(Calc.selection(initial: [1, 5], hits: [], isToggling: true) == [1, 5])
    }

    @Test("Group header rows are never selected")
    func skipsHeaders() {
        let headers: Set<Int> = [0, 4]
        let all = CGRect(x: 0, y: 0, width: 400, height: 280)
        #expect(Calc.hits(in: all, candidates: rows, isSelectable: { !headers.contains($0) }) == [1, 2, 3, 5, 6, 7, 8, 9])
        let onlyHeader = CGRect(x: 0, y: 5, width: 40, height: 10)
        #expect(Calc.hits(in: onlyHeader, candidates: rows, isSelectable: { !headers.contains($0) }).isEmpty)
    }

    @Test("Grid items need overlap on both axes")
    func gridHits() {
        let items = (0..<6).map { (index: $0, frame: CGRect(x: ($0 % 3) * 130, y: ($0 / 3) * 136, width: 118, height: 126)) }
        #expect(Calc.hits(in: CGRect(x: 120, y: 100, width: 60, height: 60), candidates: items) == [1, 4])
        #expect(Calc.hits(in: CGRect(x: 119, y: 0, width: 10, height: 260), candidates: items).isEmpty)
    }

    @Test("Scrolls near an edge only in the direction of the drag, faster further out, up to a limit")
    func autoscroll() {
        func step(_ y: CGFloat, from start: CGFloat) -> CGFloat { Calc.autoscrollStep(pointerY: y, startY: start, viewport: 100...500) }
        #expect(step(300, from: 200) == 0)
        #expect(step(495, from: 200) > 0)
        #expect(step(495, from: 499) == 0)
        #expect(step(540, from: 200) > step(495, from: 200))
        #expect(step(5000, from: 200) == 24)
        #expect(step(105, from: 300) < 0)
        #expect(step(-5000, from: 300) == -24)
        #expect(Calc.autoscrollStep(pointerY: 0, startY: 5, viewport: 0...0) == 0)
    }
}
