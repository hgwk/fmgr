import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageExportError: Error, LocalizedError, Equatable, Sendable {
    case unsupportedFormat(String)
    case cloudOnly(String)
    case unreadableImage(String)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .unsupportedFormat(name): return "Unsupported image format: \(name)"
        case let .cloudOnly(name): return "Download cloud-only file first: \(name)"
        case let .unreadableImage(name): return "Could not read image: \(name)"
        case let .writeFailed(name): return "Could not save JPEG: \(name)"
        }
    }
}

/// Pure ImageIO + UniformTypeIdentifiers exporter creating downscaled JPEG web copies without upscaling.
public enum ImageWebExporter {
    public static let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif",
    ]

    public static func isSupportedImage(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    public static func destinationURL(
        for sourceURL: URL,
        exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> URL {
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let parent = sourceURL.deletingLastPathComponent()
        return FileOperations.uniqueDestinationURL(for: "\(stem)_web.jpg", in: parent, exists: exists)
    }

    @discardableResult
    public static func exportWebCopy(
        from sourceURL: URL,
        maxPixelSize: Int = 2048,
        quality: Double = 0.82
    ) throws -> URL {
        let resolved = sourceURL.resolvingSymlinksInPath()
        let name = sourceURL.lastPathComponent
        guard isSupportedImage(resolved) else {
            throw ImageExportError.unsupportedFormat(name)
        }
        let values = try? resolved.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        guard !CloudItemStatus.isDataless(path: resolved.path),
              values?.ubiquitousItemDownloadingStatus != .notDownloaded else {
            throw ImageExportError.cloudOnly(name)
        }
        guard let source = CGImageSourceCreateWithURL(resolved as CFURL, nil) else {
            throw ImageExportError.unreadableImage(name)
        }

        var effectiveMax = max(1, maxPixelSize)
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = props[kCGImagePropertyPixelWidth] as? Int,
           let height = props[kCGImagePropertyPixelHeight] as? Int,
           width > 0, height > 0 {
            effectiveMax = min(effectiveMax, max(width, height))
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: effectiveMax,
            kCGImageSourceShouldCacheImmediately: false,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageExportError.unreadableImage(name)
        }

        let destURL = destinationURL(for: sourceURL)
        guard let destination = CGImageDestinationCreateWithURL(
            destURL as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageExportError.writeFailed(destURL.lastPathComponent)
        }

        let destProps: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, destProps as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: destURL)
            throw ImageExportError.writeFailed(destURL.lastPathComponent)
        }
        return destURL
    }
}
