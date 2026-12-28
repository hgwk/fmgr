import AppKit
import FmgrCore
import UniformTypeIdentifiers

@MainActor
final class IconCache {
    static let shared = IconCache()

    private let cache = NSCache<NSString, NSImage>()
    private let homePath = DirectoryHistory.normalize(NSHomeDirectory())

    private init() {
        cache.countLimit = 512
        cache.totalCostLimit = 16 * 1024 * 1024
    }

    static func estimatedBitmapCost(_ image: NSImage) -> Int {
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return max(1, cg.width * cg.height * 4)
        }
        return max(1, Int(ceil(image.size.width * image.size.height * 16)))
    }

    func icon(for entry: FileEntry, size: CGFloat = 16) -> NSImage {
        let isSpecialFolder = entry.isDirectory && !entry.isPackage && !entry.isSymlink && mayHaveSystemFolderIcon(entry.url)
        let key: String
        if entry.isPackage || entry.isSymlink || isSpecialFolder {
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
        let image: NSImage
        if entry.isDirectory && !entry.isPackage && !entry.isSymlink && !isSpecialFolder {
            image = NSWorkspace.shared.icon(for: .folder)
        } else {
            image = NSWorkspace.shared.icon(forFile: entry.path)
        }
        let copy = (image.copy() as? NSImage) ?? image
        copy.size = NSSize(width: size, height: size)
        cache.setObject(copy, forKey: key as NSString, cost: Self.estimatedBitmapCost(copy))
        return copy
    }

    private func mayHaveSystemFolderIcon(_ url: URL) -> Bool {
        let parent = DirectoryHistory.normalize(url.deletingLastPathComponent().path)
        return parent == homePath || parent == "/"
    }

    func icon(forPath path: String, size: CGFloat = 16) -> NSImage {
        let key = "preview:\(Int(size)):\(path)"
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: path)
        let copy = (image.copy() as? NSImage) ?? image
        copy.size = NSSize(width: size, height: size)
        cache.setObject(copy, forKey: key as NSString, cost: Self.estimatedBitmapCost(copy))
        return copy
    }
}
