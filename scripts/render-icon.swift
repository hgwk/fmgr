// Renders the fmgr app icon (Option #4): dark gunmetal squircle + cobalt floating tab + white/ice outline body.
// Exact Figma Group 3 (7:41) SVG geometry in viewBox 0..640 x 0..570.
// Usage: swift scripts/render-icon.swift OUT.icns [PREVIEW.png]

import CoreGraphics
import Foundation
import ImageIO

let canvas: CGFloat = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
var shadowScale: CGFloat = 1

func shadow(_ ctx: CGContext, y: CGFloat = 0, blur: CGFloat, _ c: CGColor) {
    ctx.setShadow(offset: CGSize(width: 0, height: y * shadowScale), blur: blur * shadowScale, color: c)
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    let ch = { (shift: UInt32) in CGFloat((hex >> shift) & 0xFF) / 255 }
    return CGColor(colorSpace: space, components: [ch(16), ch(8), ch(0), alpha])!
}

func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))!
}

func squircle(in rect: CGRect, exponent: CGFloat = 5) -> CGPath {
    let path = CGMutablePath()
    let a = rect.width / 2, b = rect.height / 2, steps = 720
    for i in 0..<steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let p = CGPoint(
            x: rect.midX + a * copysign(pow(abs(cos(t)), 2 / exponent), cos(t)),
            y: rect.midY + b * copysign(pow(abs(sin(t)), 2 / exponent), sin(t))
        )
        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    path.closeSubpath()
    return path
}

func drawTile(_ ctx: CGContext, tile: CGPath, rect: CGRect) {
    ctx.saveGState()
    shadow(ctx, y: -10, blur: 28, color(0x000000, 0.30))
    ctx.addPath(tile)
    ctx.setFillColor(color(0x181A1F))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    let surface = gradient([(color(0x24262C), 0), (color(0x101216), 1)])
    ctx.drawLinearGradient(surface, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])

    // Subtle 4pt top catchlight rim.
    ctx.addPath(tile)
    ctx.setLineWidth(4)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rim = gradient([
        (color(0xFFFFFF, 0.25), 0),
        (color(0xFFFFFF, 0.0), 0.5),
        (color(0x000000, 0.14), 1),
    ])
    ctx.drawLinearGradient(rim, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
    ctx.restoreGState()
}

func drawFigmaV3Mark(_ ctx: CGContext, in tileRect: CGRect, pixels: Int) {
    let mw = tileRect.width * 0.66
    let mh = mw * (570.0 / 640.0)
    let s = mw / 640.0
    let x0 = tileRect.midX - mw / 2
    let y0 = tileRect.midY - mh / 2
    let strokeW = 50.0 * s

    // 1. Top floating cobalt tab line: SVG (112, 25) -> (302, 25)
    let tabY = y0 + (570.0 - 25.0) * s
    let tabPath = CGMutablePath()
    tabPath.move(to: CGPoint(x: x0 + 112.0 * s, y: tabY))
    tabPath.addLine(to: CGPoint(x: x0 + 302.0 * s, y: tabY))
    let tabStroke = tabPath.copy(strokingWithWidth: strokeW, lineCap: .round, lineJoin: .round, miterLimit: 4)

    ctx.saveGState()
    if pixels <= 32 {
        ctx.addPath(tabStroke)
        ctx.setFillColor(color(0x2F94FF))
        ctx.fillPath()
    } else {
        shadow(ctx, y: 0, blur: 12.0 * s, color(0x0880F7, 0.45))
        ctx.addPath(tabStroke)
        ctx.setFillColor(color(0x0880F7))
        ctx.fillPath()
    }
    ctx.restoreGState()

    if pixels > 32 {
        ctx.saveGState()
        ctx.addPath(tabStroke)
        ctx.clip()
        let tabGrad = gradient([(color(0x3B9EFF), 0), (color(0x0664D9), 1)])
        ctx.drawLinearGradient(
            tabGrad,
            start: CGPoint(x: x0 + 87.0 * s, y: tabY + strokeW / 2),
            end: CGPoint(x: x0 + 327.0 * s, y: tabY - strokeW / 2),
            options: []
        )
        ctx.restoreGState()
    }

    // 2. Rounded folder body outline: SVG x=25, y=95, w=590, h=450, rx=75
    let bodyRect = CGRect(
        x: x0 + 25.0 * s,
        y: y0 + (570.0 - 95.0 - 450.0) * s,
        width: 590.0 * s,
        height: 450.0 * s
    )
    let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: 75.0 * s, cornerHeight: 75.0 * s, transform: nil)
    let bodyStroke = bodyPath.copy(strokingWithWidth: strokeW, lineCap: .round, lineJoin: .round, miterLimit: 4)

    ctx.saveGState()
    ctx.addPath(bodyStroke)
    if pixels <= 32 {
        ctx.setFillColor(color(0xEEF4FF))
        ctx.fillPath()
    } else {
        ctx.clip()
        let bodyGrad = gradient([(color(0xFFFFFF), 0), (color(0xC6D4EC), 1)])
        ctx.drawLinearGradient(
            bodyGrad,
            start: CGPoint(x: bodyRect.midX, y: bodyRect.maxY + strokeW / 2),
            end: CGPoint(x: bodyRect.midX, y: bodyRect.minY - strokeW / 2),
            options: []
        )
    }
    ctx.restoreGState()
}

func renderIcon(pixels: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    shadowScale = CGFloat(pixels) / canvas
    ctx.scaleBy(x: shadowScale, y: shadowScale)
    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    drawTile(ctx, tile: squircle(in: tileRect), rect: tileRect)
    drawFigmaV3Mark(ctx, in: tileRect, pixels: pixels)
    return ctx.makeImage()!
}

struct RenderError: Error, CustomStringConvertible { let description: String }

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        throw RenderError(description: "cannot write \(url.path)")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw RenderError(description: "cannot finalize \(url.path)") }
}

func run() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let outPath = args.first, outPath.hasSuffix(".icns") else {
        FileHandle.standardError.write(Data("usage: swift scripts/render-icon.swift OUT.icns [PREVIEW.png]\n".utf8)); exit(2)
    }
    let fm = FileManager.default
    let work = URL(fileURLWithPath: "/tmp").appendingPathComponent("fmgr-icon-\(UUID().uuidString)")
    let iconset = work.appendingPathComponent("AppIcon.iconset")
    try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: work) }
    for points in [16, 32, 128, 256, 512] {
        try writePNG(renderIcon(pixels: points), to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
        try writePNG(renderIcon(pixels: points * 2), to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
    }
    let staged = work.appendingPathComponent("AppIcon.icns")
    let iconutil = Process(); iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["-c", "icns", "-o", staged.path, iconset.path]; try iconutil.run(); iconutil.waitUntilExit()
    guard iconutil.terminationStatus == 0 else { throw RenderError(description: "iconutil failed") }
    let out = URL(fileURLWithPath: outPath)
    if fm.fileExists(atPath: out.path) { _ = try fm.replaceItemAt(out, withItemAt: staged) } else { try fm.moveItem(at: staged, to: out) }
    print("wrote \(out.path)")
    if args.count > 1 {
        let p = URL(fileURLWithPath: args[1]); try fm.createDirectory(at: p.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writePNG(renderIcon(pixels: 1024), to: p); print("wrote \(p.path)")
    }
}

do { try run() } catch { FileHandle.standardError.write(Data("render-icon: \(error)\n".utf8)); exit(1) }
