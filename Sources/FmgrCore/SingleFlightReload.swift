/// Keeps automatic reloads from overlapping: changes seen while one runs are answered by exactly one more run.
public struct SingleFlightReload: Equatable, Sendable {
    public private(set) var activeID: Int?
    public private(set) var isDirty = false
    private var lastID = 0

    public init() {}

    /// Starts an explicit run. It replaces the active one, and it also covers every change seen so far.
    public mutating func begin() -> Int {
        lastID += 1
        activeID = lastID
        isDirty = false
        return lastID
    }

    /// Starts an automatic run, or remembers that one is needed and returns `nil` while another is active.
    public mutating func beginIfIdle() -> Int? {
        guard activeID == nil else {
            isDirty = true
            return nil
        }
        return begin()
    }

    /// Returns whether a follow-up run is needed. The end of a replaced run is ignored.
    public mutating func finish(_ id: Int) -> Bool {
        guard activeID == id else { return false }
        activeID = nil
        defer { isDirty = false }
        return isDirty
    }
}
