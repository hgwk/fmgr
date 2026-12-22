import Foundation

public struct RecentChangeEntry: Equatable, Sendable {
    public let detectedAt: Date
    public let expiresAt: Date

    public init(detectedAt: Date, expiresAt: Date) {
        self.detectedAt = detectedAt
        self.expiresAt = expiresAt
    }
}

/// Tracks watcher-driven file creations and modifications in the active directory for a bounded TTL.
public struct RecentChangeTracker: Equatable, Sendable {
    public static let defaultTTL: TimeInterval = 60

    public let ttl: TimeInterval
    public private(set) var baselineDirectory: String?
    public private(set) var baselineModifiedByPath: [String: Date] = [:]
    public private(set) var highlighted: [String: RecentChangeEntry] = [:]

    public init(ttl: TimeInterval = RecentChangeTracker.defaultTTL) {
        self.ttl = max(1, ttl)
    }

    public static func canonicalKey(_ path: String) -> String {
        DirectoryHistory.normalize(path).precomposedStringWithCanonicalMapping
    }

    public mutating func pruneExpired(at now: Date = Date()) {
        highlighted = highlighted.filter { $0.value.expiresAt > now }
    }

    public mutating func update(
        directory: String,
        entries: [FileEntry],
        fromWatcher: Bool,
        now: Date = Date()
    ) {
        pruneExpired(at: now)
        let normDir = Self.canonicalKey(directory)
        var currentMap: [String: Date] = [:]
        currentMap.reserveCapacity(entries.count)
        for entry in entries {
            currentMap[Self.canonicalKey(entry.path)] = entry.modifiedAt ?? .distantPast
        }

        if !fromWatcher || normDir != baselineDirectory {
            if normDir != baselineDirectory {
                highlighted.removeAll()
            } else {
                highlighted = highlighted.filter { currentMap.keys.contains($0.key) }
            }
            baselineDirectory = normDir
            baselineModifiedByPath = currentMap
            return
        }

        let expiry = now.addingTimeInterval(ttl)
        for (key, modDate) in currentMap {
            if let baselineDate = baselineModifiedByPath[key] {
                if modDate > baselineDate {
                    highlighted[key] = RecentChangeEntry(detectedAt: now, expiresAt: expiry)
                }
            } else {
                highlighted[key] = RecentChangeEntry(detectedAt: now, expiresAt: expiry)
            }
        }
        highlighted = highlighted.filter { currentMap.keys.contains($0.key) }
        baselineModifiedByPath = currentMap
    }

    public func isHighlighted(_ path: String, at now: Date = Date()) -> Bool {
        guard let entry = highlighted[Self.canonicalKey(path)] else { return false }
        return entry.expiresAt > now
    }

    public func activeKeys(at now: Date = Date()) -> Set<String> {
        Set(highlighted.compactMap { key, entry in
            entry.expiresAt > now ? key : nil
        })
    }

    public func earliestExpiration(at now: Date = Date()) -> Date? {
        highlighted.values
            .map(\.expiresAt)
            .filter { $0 > now }
            .min()
    }

    public func latestChangedPath(in entries: [FileEntry], at now: Date = Date()) -> String? {
        var best: (entry: FileEntry, detectedAt: Date, modifiedAt: Date)?
        for entry in entries {
            let key = Self.canonicalKey(entry.path)
            guard let record = highlighted[key], record.expiresAt > now else { continue }
            let mod = entry.modifiedAt ?? .distantPast
            if let current = best {
                if record.detectedAt > current.detectedAt
                    || (record.detectedAt == current.detectedAt && mod > current.modifiedAt) {
                    best = (entry, record.detectedAt, mod)
                }
            } else {
                best = (entry, record.detectedAt, mod)
            }
        }
        return best?.entry.path
    }

    public static func mostRecentlyModifiedPath(in entries: [FileEntry]) -> String? {
        let files = entries.filter { !$0.isTraversableDirectory }
        let candidates = files.isEmpty ? entries : files
        return candidates.max {
            ($0.modifiedAt ?? .distantPast) < ($1.modifiedAt ?? .distantPast)
        }?.path
    }
}
