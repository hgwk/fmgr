import Foundation

/// Finder-style relative date sections for List View grouping by `modifiedAt`.
public enum DateGroupBucket: Equatable, Hashable, Sendable {
    case today
    case yesterday
    case previous7Days
    case previous30Days
    case earlierInYear(Int)
    case year(Int)
    case noDate

    public var title: String {
        switch self {
        case .today: return "Today"
        case .yesterday: return "Yesterday"
        case .previous7Days: return "Previous 7 Days"
        case .previous30Days: return "Previous 30 Days"
        case let .earlierInYear(year): return "Earlier in \(year)"
        case let .year(year): return "\(year)"
        case .noDate: return "No Date"
        }
    }
}

public enum ListRowItem: Equatable, Sendable {
    case header(bucket: DateGroupBucket, title: String, count: Int)
    case entry(FileEntry)

    public var entry: FileEntry? {
        if case let .entry(item) = self { return item }
        return nil
    }
}

public enum DateGrouping {
    public static func bucket(
        for date: Date?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> DateGroupBucket {
        guard let date else { return .noDate }
        let todayStart = calendar.startOfDay(for: now)
        let dateStart = calendar.startOfDay(for: date)
        let daysAgo = calendar.dateComponents([.day], from: dateStart, to: todayStart).day ?? 0
        if daysAgo <= 0 { return .today }
        if daysAgo == 1 { return .yesterday }
        if daysAgo <= 7 { return .previous7Days }
        if daysAgo <= 30 { return .previous30Days }
        let dateYear = calendar.component(.year, from: dateStart)
        let nowYear = calendar.component(.year, from: todayStart)
        return dateYear == nowYear ? .earlierInYear(dateYear) : .year(dateYear)
    }

    public static func buildRows(
        entries: [FileEntry],
        ascendingDates: Bool = false,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ListRowItem] {
        guard !entries.isEmpty else { return [] }
        var grouped: [DateGroupBucket: [FileEntry]] = [:]
        for entry in entries {
            let key = bucket(for: entry.modifiedAt, now: now, calendar: calendar)
            grouped[key, default: []].append(entry)
        }
        let sortedBuckets = grouped.keys.sorted { lhs, rhs in
            let lRank = sortKey(for: lhs, ascendingDates: ascendingDates)
            let rRank = sortKey(for: rhs, ascendingDates: ascendingDates)
            return lRank < rRank
        }
        var rows: [ListRowItem] = []
        rows.reserveCapacity(entries.count + sortedBuckets.count)
        for bucket in sortedBuckets {
            guard let items = grouped[bucket], !items.isEmpty else { continue }
            rows.append(.header(bucket: bucket, title: bucket.title, count: items.count))
            for item in items {
                rows.append(.entry(item))
            }
        }
        return rows
    }

    private static func sortKey(for bucket: DateGroupBucket, ascendingDates: Bool) -> (Int, Int) {
        if ascendingDates {
            switch bucket {
            case let .year(year): return (0, year)
            case let .earlierInYear(year): return (1, year)
            case .previous30Days: return (2, 0)
            case .previous7Days: return (3, 0)
            case .yesterday: return (4, 0)
            case .today: return (5, 0)
            case .noDate: return (6, 0)
            }
        }
        switch bucket {
        case .today: return (0, 0)
        case .yesterday: return (1, 0)
        case .previous7Days: return (2, 0)
        case .previous30Days: return (3, 0)
        case let .earlierInYear(year): return (4, -year)
        case let .year(year): return (5, -year)
        case .noDate: return (6, 0)
        }
    }
}
