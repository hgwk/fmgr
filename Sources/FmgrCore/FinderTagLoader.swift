import Foundation

/// Fills in `FileEntry.tags` after a folder is listed.
/// Tags cost one system call per file, more than the rest of the listing, so big or remote folders are shown first.
public enum FinderTagLoader {
    static let immediateLimit = 2_000
    private static let batchSize = 2_000
    private static let workers = 4

    /// Tags that can be shown at once. When `isComplete` is false they come from `known`, and `loadAll` must follow.
    public static func loadQuickly(
        _ entries: [FileEntry],
        in folder: URL,
        known: [String: [FinderTag]]
    ) -> (entries: [FileEntry], isComplete: Bool) {
        if entries.count <= immediateLimit, isOnLocalVolume(folder), let loaded = loadAll(entries) {
            return (loaded, true)
        }
        guard !known.isEmpty else { return (entries, false) }
        return (entries.map { $0.withTags(known[$0.path] ?? []) }, false)
    }

    /// Reads every entry's tags from disk. Returns `nil` when the current task is cancelled.
    public static func loadAll(_ entries: [FileEntry]) -> [FileEntry]? {
        var result = entries
        for start in stride(from: 0, to: entries.count, by: batchSize) {
            if Task.isCancelled { return nil }
            let batch = Array(entries[start..<min(start + batchSize, entries.count)])
            for (offset, tags) in readBatch(batch) { result[start + offset] = batch[offset].withTags(tags) }
        }
        return result
    }

    public static func knownTags(in entries: [FileEntry]) -> [String: [FinderTag]] {
        var known: [String: [FinderTag]] = [:]
        for entry in entries where !entry.tags.isEmpty { known[entry.path] = entry.tags }
        return known
    }

    private static func readBatch(_ batch: [FileEntry]) -> [(Int, [FinderTag])] {
        let lock = NSLock()
        nonisolated(unsafe) var found: [(Int, [FinderTag])] = []
        let share = (batch.count + workers - 1) / workers
        DispatchQueue.concurrentPerform(iterations: workers) { worker in
            var mine: [(Int, [FinderTag])] = []
            for index in min(worker * share, batch.count)..<min((worker + 1) * share, batch.count) {
                let tags = FinderTags.read(path: batch[index].path)
                if tags != batch[index].tags { mine.append((index, tags)) }
            }
            lock.withLock { found += mine }
        }
        return found
    }

    private static func isOnLocalVolume(_ folder: URL) -> Bool {
        (try? folder.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal ?? false
    }
}
