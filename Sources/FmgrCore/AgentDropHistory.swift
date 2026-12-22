import Foundation

public struct AgentDropRecord: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let path: String
    public let sender: String?
    public let note: String?
    public let actionSummary: String
    public let timestamp: Date

    public init(
        id: UUID = UUID(),
        path: String,
        sender: String? = nil,
        note: String? = nil,
        actionSummary: String,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.path = path
        self.sender = sender
        self.note = note
        self.actionSummary = actionSummary
        self.timestamp = timestamp
    }

    public var displayName: String {
        DirectoryHistory.displayTitle(for: path)
    }

    public var compactPath: String {
        VisitHistory.compactPath(path)
    }
}

/// Bounded newest-first ring buffer of recent path-bearing agent/CLI drops.
public struct AgentDropHistory: Equatable, Sendable {
    public static let defaultCapacity = 10

    public let capacity: Int
    public private(set) var records: [AgentDropRecord] = []

    public init(capacity: Int = AgentDropHistory.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    public mutating func record(
        path: String,
        sender: String? = nil,
        note: String? = nil,
        actionSummary: String,
        timestamp: Date = Date(),
        id: UUID = UUID()
    ) {
        let entry = AgentDropRecord(
            id: id,
            path: path,
            sender: sender?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            note: note?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            actionSummary: actionSummary,
            timestamp: timestamp
        )
        records.insert(entry, at: 0)
        if records.count > capacity {
            records.removeLast(records.count - capacity)
        }
    }

    public mutating func clear() {
        records.removeAll()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
