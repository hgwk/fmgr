/// One folder as it was read for Column View. An unreadable folder has no entries, so its error is part of the
/// comparison: otherwise it would look the same as an empty one.
public struct LoadedFolder: Equatable, Sendable {
    public let path: String
    public var entries: [FileEntry]
    public let error: String?

    public init(path: String, entries: [FileEntry], error: String? = nil) {
        self.path = path
        self.entries = entries
        self.error = error
    }
}
