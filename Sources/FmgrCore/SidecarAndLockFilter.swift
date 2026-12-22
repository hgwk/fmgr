import Foundation

public enum SidecarAndLockFilter {
    public static let officeExtensions: Set<String> = ["docx", "xlsx", "pptx"]
    public static let sidecarSuffixes: [String] = [
        ".transcript.json",
        ".reviews.json",
        ".release-reuse.json",
        ".meta.json",
    ]

    public static func canonicalKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    public static func isOfficeLockFile(name: String) -> Bool {
        name.hasPrefix("~$")
    }

    public static func isSidecarFile(name: String) -> Bool {
        if isOfficeLockFile(name: name) { return true }
        let lower = name.lowercased()
        return sidecarSuffixes.contains { lower.hasSuffix($0) }
    }

    /// Computes canonical NFC-lowercase keys for Office files that have a matching sibling `~$` lock file
    /// in `entries` with zero extra disk syscalls. Call on the unfiltered list before folding `~$*`.
    public static func officeLockedKeys(in entries: [FileEntry]) -> Set<String> {
        var lockNames: Set<String> = []
        for entry in entries where !entry.isTraversableDirectory && isOfficeLockFile(name: entry.name) {
            lockNames.insert(canonicalKey(entry.name))
        }
        guard !lockNames.isEmpty else { return [] }

        var locked: Set<String> = []
        for entry in entries where !entry.isTraversableDirectory && !isOfficeLockFile(name: entry.name) {
            let ext = (entry.name as NSString).pathExtension.lowercased()
            guard officeExtensions.contains(ext) else { continue }
            let direct = canonicalKey("~$" + entry.name)
            if lockNames.contains(direct) {
                locked.insert(canonicalKey(entry.name))
                continue
            }
            if entry.name.count > 2 {
                let shortened = canonicalKey("~$" + String(entry.name.dropFirst(2)))
                if lockNames.contains(shortened) {
                    locked.insert(canonicalKey(entry.name))
                }
            }
        }
        return locked
    }

    public static func filter(_ entries: [FileEntry], foldSidecars: Bool) -> [FileEntry] {
        guard foldSidecars else { return entries }
        return entries.filter { !isSidecarFile(name: $0.name) }
    }

    public static func hiddenSidecarCount(in entries: [FileEntry]) -> Int {
        entries.reduce(0) { $0 + (isSidecarFile(name: $1.name) ? 1 : 0) }
    }
}
