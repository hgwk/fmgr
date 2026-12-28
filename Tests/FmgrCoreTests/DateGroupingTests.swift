import Foundation
import Testing
@testable import FmgrCore

@Suite("DateGrouping")
struct DateGroupingTests {
    private static let utcCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }()

    private func utcDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        Self.utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func entry(_ name: String, _ date: Date?) -> FileEntry {
        FileEntry(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name, isDirectory: false, modifiedAt: date)
    }

    @Test("classifies all relative date bucket boundaries including future and nil dates")
    func bucketBoundaries() {
        let cal = Self.utcCalendar
        let now = utcDate(2026, 6, 15, 14)

        #expect(DateGrouping.bucket(for: utcDate(2026, 6, 18), now: now, calendar: cal) == .today)
        #expect(DateGrouping.bucket(for: utcDate(2026, 6, 15, 0), now: now, calendar: cal) == .today)
        #expect(DateGrouping.bucket(for: utcDate(2026, 6, 14, 23), now: now, calendar: cal) == .yesterday)
        #expect(DateGrouping.bucket(for: utcDate(2026, 6, 13), now: now, calendar: cal) == .previous7Days)
        #expect(DateGrouping.bucket(for: utcDate(2026, 6, 8), now: now, calendar: cal) == .previous7Days)
        #expect(DateGrouping.bucket(for: utcDate(2026, 6, 7), now: now, calendar: cal) == .previous30Days)
        #expect(DateGrouping.bucket(for: utcDate(2026, 5, 16), now: now, calendar: cal) == .previous30Days)
        #expect(DateGrouping.bucket(for: utcDate(2026, 5, 15), now: now, calendar: cal) == .earlierInYear(2026))
        #expect(DateGrouping.bucket(for: utcDate(2025, 12, 31), now: now, calendar: cal) == .year(2025))
        #expect(DateGrouping.bucket(for: utcDate(2024, 1, 1), now: now, calendar: cal) == .year(2024))
        #expect(DateGrouping.bucket(for: nil, now: now, calendar: cal) == .noDate)
    }

    @Test("orders buckets newest-first or oldest-first with noDate always last and preserves entry order")
    func rowOrderingAndEntryPreservation() {
        let cal = Self.utcCalendar
        let now = utcDate(2026, 6, 15, 12)
        let items = [
            entry("undated.txt", nil),
            entry("older2024.txt", utcDate(2024, 3, 1)),
            entry("y2025.txt", utcDate(2025, 11, 20)),
            entry("jan2026.txt", utcDate(2026, 1, 10)),
            entry("may2026.txt", utcDate(2026, 5, 25)),
            entry("week.txt", utcDate(2026, 6, 10)),
            entry("yest.txt", utcDate(2026, 6, 14)),
            entry("todayB.txt", utcDate(2026, 6, 15, 8)),
            entry("todayA.txt", utcDate(2026, 6, 15, 10)),
        ]

        let newestFirst = DateGrouping.buildRows(entries: items, ascendingDates: false, now: now, calendar: cal)
        let newestHeaders = newestFirst.compactMap { row -> String? in
            if case let .header(_, title, count) = row { return "\(title) (\(count))" }
            return nil
        }
        #expect(newestHeaders == [
            "Today (2)",
            "Yesterday (1)",
            "Previous 7 Days (1)",
            "Previous 30 Days (1)",
            "Earlier in 2026 (1)",
            "2025 (1)",
            "2024 (1)",
            "No Date (1)",
        ])
        // Today preserves input order [todayB.txt, todayA.txt].
        #expect(newestFirst[1] == .entry(items[7]))
        #expect(newestFirst[2] == .entry(items[8]))

        let oldestFirst = DateGrouping.buildRows(entries: items, ascendingDates: true, now: now, calendar: cal)
        let oldestHeaders = oldestFirst.compactMap { row -> String? in
            if case let .header(_, title, _) = row { return title }
            return nil
        }
        #expect(oldestHeaders == [
            "2024",
            "2025",
            "Earlier in 2026",
            "Previous 30 Days",
            "Previous 7 Days",
            "Yesterday",
            "Today",
            "No Date",
        ])
    }

    @Test("legacy TabState JSON without groupByDate decodes as false and toggle persists")
    @MainActor
    func tabStateBackwardCompatibility() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "history": { "entries": ["/tmp"], "index": 0 },
          "viewMode": "list",
          "sortKey": "name",
          "sortAscending": true,
          "showHidden": false,
          "isPinned": false
        }
        """
        let decoded = try JSONDecoder().decode(TabState.self, from: Data(legacyJSON.utf8))
        #expect(!decoded.isGroupedByDate)

        let store = SessionStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-dg-\(UUID().uuidString).json"))
        let session = SessionController(store: store, homePath: "/tmp", persistsToDisk: false)
        #expect(session.activeTab()?.isGroupedByDate == false)
        session.toggleGroupByDate()
        #expect(session.activeTab()?.isGroupedByDate == true)
        session.toggleGroupByDate()
        #expect(session.activeTab()?.isGroupedByDate == false)
    }
}
