import AppKit
import FmgrCore

@MainActor
final class IconCache {
    static let shared = IconCache()

    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 512
    }

    func icon(for entry: FileEntry, size: CGFloat = 16) -> NSImage {
        let key: String
        if entry.isPackage || entry.isSymlink {
            key = "path:\(Int(size)):\(entry.path)"
        } else if entry.isDirectory {
            key = "dir:\(Int(size))"
        } else {
            let ext = entry.url.pathExtension.lowercased()
            key = "ext:\(Int(size)):\(ext)"
        }
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: entry.path)
        let copy = (image.copy() as? NSImage) ?? image
        copy.size = NSSize(width: size, height: size)
        cache.setObject(copy, forKey: key as NSString)
        return copy
    }

    func icon(forPath path: String, size: CGFloat = 16) -> NSImage {
        let key = "preview:\(Int(size)):\(path)"
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: path)
        let copy = (image.copy() as? NSImage) ?? image
        copy.size = NSSize(width: size, height: size)
        cache.setObject(copy, forKey: key as NSString)
        return copy
    }
}
