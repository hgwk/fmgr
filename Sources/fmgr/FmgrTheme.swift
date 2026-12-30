import AppKit

/// Lightweight AppKit adaptation of rcrd's CNC metal + cobalt LED visual identity.
/// Neutral gunmetal/satin-silver chrome keeps file lists flat, crisp, and fast;
/// cobalt/azure is reserved strictly for active LED indicators, focus, and selection.
@MainActor
enum FmgrTheme {
    static let cobalt = NSColor(hex: 0x0880F7)
    static let iceBlue = NSColor(hex: 0xCFE2FF)
    static let headingCobalt = NSColor(hex: 0x204493)
    static let steelInk = NSColor(hex: 0xC9CCD1)
    static let graphiteInk = NSColor(hex: 0x1C1E22)
    static let activePaneLED = cobalt

    static let chassis = adaptive(dark: NSColor(hex: 0x222428), light: NSColor(hex: 0xE6E8EB))
    static let chassisDeep = adaptive(dark: NSColor(hex: 0x1A1C1F), light: NSColor(hex: 0xD8DBE0))
    static let canvasFloor = adaptive(dark: NSColor(hex: 0x1C1E22), light: NSColor(hex: 0xFFFFFF))
    static let windowGlassTint = adaptive(
        dark: NSColor(red: 22.0 / 255.0, green: 24.0 / 255.0, blue: 28.0 / 255.0, alpha: 0.48),
        light: NSColor(red: 246.0 / 255.0, green: 247.0 / 255.0, blue: 249.0 / 255.0, alpha: 0.58)
    )
    static let floatingGlassFill = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.055),
        light: NSColor(white: 1.0, alpha: 0.52)
    )
    static let splitPaneActiveFill = adaptive(
        dark: NSColor(white: 0.0, alpha: 0.20),
        light: NSColor(white: 1.0, alpha: 0.86)
    )
    static let splitPaneInactiveFill = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.015),
        light: NSColor(white: 1.0, alpha: 0.36)
    )
    static let splitPaneActiveBorder = adaptive(
        dark: cobalt.withAlphaComponent(0.55),
        light: cobalt.withAlphaComponent(0.45)
    )
    static let splitPaneInactiveBorder = hairline
    static let tabActiveFill = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.10),
        light: NSColor(white: 1.0, alpha: 0.68)
    )
    static let tabHoverFill = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.05),
        light: NSColor(white: 0.0, alpha: 0.045)
    )
    static let sidebarSelectionFill = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.11),
        light: NSColor(white: 0.0, alpha: 0.085)
    )
    static let wellFill = adaptive(
        dark: NSColor(white: 0.0, alpha: 0.30),
        light: NSColor(white: 0.0, alpha: 0.055)
    )
    static let hairline = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.12),
        light: NSColor(white: 0.0, alpha: 0.10)
    )
    static let hairlineStrong = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.20),
        light: NSColor(white: 0.0, alpha: 0.16)
    )
    static let lipHighlight = adaptive(
        dark: NSColor(white: 1.0, alpha: 0.16),
        light: NSColor(white: 1.0, alpha: 0.90)
    )
    // Neutral button surface: quiet at rest, brighter on hover, sunken while pressed.
    static let controlFill = adaptive(dark: NSColor(white: 1, alpha: 0.08), light: NSColor(white: 1, alpha: 0.72))
    static let controlHoverFill = adaptive(dark: NSColor(white: 1, alpha: 0.13), light: NSColor(white: 1, alpha: 0.90))
    static let controlPressedFill = adaptive(dark: NSColor(white: 1, alpha: 0.04), light: NSColor(white: 0, alpha: 0.06))
    static let controlDisabledFill = adaptive(dark: NSColor(white: 1, alpha: 0.04), light: NSColor(white: 1, alpha: 0.36))
    static let controlBorder = adaptive(dark: NSColor(white: 1, alpha: 0.16), light: NSColor(white: 0, alpha: 0.12))
    static let controlLip = adaptive(dark: NSColor(white: 1, alpha: 0.10), light: NSColor(white: 1, alpha: 0.90))
    static let cobaltSoft = adaptive(
        dark: NSColor(hex: 0x0880F7, alpha: 0.18),
        light: NSColor(hex: 0x0880F7, alpha: 0.10)
    )
    static let accentText = adaptive(dark: iceBlue, light: headingCobalt)
    static let secondaryInk = adaptive(
        dark: NSColor(hex: 0xC9CCD1, alpha: 0.66),
        light: NSColor(hex: 0x1C1E22, alpha: 0.58)
    )
    static let oledTop = adaptive(dark: NSColor(hex: 0x070D1D, alpha: 0.82), light: NSColor(hex: 0xEDF3FC, alpha: 0.82))
    static let oledBottom = adaptive(dark: NSColor(hex: 0x0C1836, alpha: 0.82), light: NSColor(hex: 0xDCE7F7, alpha: 0.82))

    static func monoDigit(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        .monospacedDigitSystemFont(ofSize: size, weight: weight)
    }

    static func cgColor(_ color: NSColor, for appearance: NSAppearance) -> CGColor {
        var resolved = color.cgColor
        appearance.performAsCurrentDrawingAppearance {
            resolved = color.cgColor
        }
        return resolved
    }

    static func applyRecessedWell(
        _ layer: CALayer?,
        cornerRadius: CGFloat = 6,
        borderWidth: CGFloat = 0.5,
        appearance: NSAppearance
    ) {
        guard let layer else { return }
        layer.cornerRadius = cornerRadius
        layer.backgroundColor = cgColor(wellFill, for: appearance)
        layer.borderWidth = borderWidth
        layer.borderColor = cgColor(hairline, for: appearance)
    }

    static func applyHairlineBorder(
        _ layer: CALayer?,
        cornerRadius: CGFloat = 6,
        color: NSColor = hairline,
        borderWidth: CGFloat = 0.5,
        appearance: NSAppearance
    ) {
        guard let layer else { return }
        layer.cornerRadius = cornerRadius
        layer.borderWidth = borderWidth
        layer.borderColor = cgColor(color, for: appearance)
    }

    static func hairlineView(horizontal: Bool = true) -> NSView {
        let view = HairlineView()
        view.translatesAutoresizingMaskIntoConstraints = false
        if horizontal {
            view.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        } else {
            view.widthAnchor.constraint(equalToConstant: 0.5).isActive = true
        }
        return view
    }

    private static func adaptive(dark: NSColor, light: NSColor) -> NSColor {
        NSColor(name: nil) { @Sendable appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]) == .darkAqua
                || appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]) == .vibrantDark
            return isDark ? dark : light
        }
    }
}

@MainActor
final class HairlineView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.hairline, for: effectiveAppearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        let r = CGFloat((hex >> 16) & 0xFF) / 255
        let g = CGFloat((hex >> 8) & 0xFF) / 255
        let b = CGFloat(hex & 0xFF) / 255
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}
