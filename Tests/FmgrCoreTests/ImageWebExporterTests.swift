import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import FmgrCore

@Suite("ImageWebExporter")
struct ImageWebExporterTests {
    private func writePNG(at url: URL, width: Int, height: Int) throws {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw ImageExportError.writeFailed("context")
        }
        ctx.setFillColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw ImageExportError.writeFailed("png")
        }
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))
    }

    private func readDimensions(at url: URL) -> (Int, Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return (w, h)
    }

    @Test("supported extension filtering and collision-safe naming")
    func extensionsAndNaming() {
        #expect(ImageWebExporter.isSupportedImage(URL(fileURLWithPath: "/tmp/a.JPG")))
        #expect(ImageWebExporter.isSupportedImage(URL(fileURLWithPath: "/tmp/a.heic")))
        #expect(ImageWebExporter.isSupportedImage(URL(fileURLWithPath: "/tmp/a.webp")))
        #expect(!ImageWebExporter.isSupportedImage(URL(fileURLWithPath: "/tmp/a.pdf")))
        #expect(!ImageWebExporter.isSupportedImage(URL(fileURLWithPath: "/tmp/a.txt")))

        let src = URL(fileURLWithPath: "/tmp/demo/photo.png")
        let first = ImageWebExporter.destinationURL(for: src, exists: { _ in false })
        #expect(first.lastPathComponent == "photo_web.jpg")

        let second = ImageWebExporter.destinationURL(for: src, exists: { $0.lastPathComponent == "photo_web.jpg" })
        #expect(second.lastPathComponent == "photo_web copy.jpg")
    }

    @Test("downscales large images to 2048px without upscaling small images")
    func exportDimensionsAndNoUpscale() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-img-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let largeURL = root.appendingPathComponent("banner.png")
        let smallURL = root.appendingPathComponent("thumb.png")
        try writePNG(at: largeURL, width: 3000, height: 2000)
        try writePNG(at: smallURL, width: 400, height: 300)

        let largeOut = try ImageWebExporter.exportWebCopy(from: largeURL, maxPixelSize: 2048, quality: 0.82)
        let smallOut = try ImageWebExporter.exportWebCopy(from: smallURL, maxPixelSize: 2048, quality: 0.82)
        let secondLargeOut = try ImageWebExporter.exportWebCopy(from: largeURL, maxPixelSize: 2048, quality: 0.82)

        #expect(largeOut.lastPathComponent == "banner_web.jpg")
        #expect(secondLargeOut.lastPathComponent == "banner_web copy.jpg")
        #expect(smallOut.lastPathComponent == "thumb_web.jpg")

        let largeDims = readDimensions(at: largeOut)
        #expect(largeDims?.0 == 2048)
        #expect(largeDims?.1 == 1365)

        let smallDims = readDimensions(at: smallOut)
        #expect(smallDims?.0 == 400)
        #expect(smallDims?.1 == 300)
    }
}
