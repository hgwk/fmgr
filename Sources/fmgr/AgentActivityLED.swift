import AppKit

/// Subtle 6x6pt hardware RX LED pip inspired by rcrd, animated purely with GPU CAKeyframeAnimation.
/// Zero timers and zero CPU overhead when idle.
@MainActor
final class AgentActivityLED: NSView {
    enum Kind {
        case read
        case action
    }

    private let hoverLayer = CALayer()
    private let dotLayer = CALayer()
    private var trackingArea: NSTrackingArea?
    var onClick: ((AgentActivityLED) -> Void)?

    private static let dotSize: CGFloat = 6
    private static let hitSize: CGFloat = 14
    private static let timeFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        return fmt
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        translatesAutoresizingMaskIntoConstraints = false

        hoverLayer.cornerRadius = Self.hitSize / 2
        hoverLayer.opacity = 0
        layer?.addSublayer(hoverLayer)

        dotLayer.cornerRadius = Self.dotSize / 2
        dotLayer.masksToBounds = false
        dotLayer.shadowOffset = .zero
        dotLayer.shadowOpacity = 0
        dotLayer.shadowRadius = 0
        layer?.addSublayer(dotLayer)

        toolTip = "CLI / Agent Activity (idle) — click for inbox"
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.hitSize),
            heightAnchor.constraint(equalToConstant: Self.hitSize),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func layout() {
        super.layout()
        hoverLayer.frame = bounds
        hoverLayer.cornerRadius = min(bounds.width, bounds.height) / 2
        dotLayer.frame = CGRect(
            x: (bounds.width - Self.dotSize) / 2,
            y: (bounds.height - Self.dotSize) / 2,
            width: Self.dotSize,
            height: Self.dotSize
        )
        dotLayer.cornerRadius = Self.dotSize / 2
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseEntered(with event: NSEvent) {
        hoverLayer.backgroundColor = hoverColor(for: effectiveAppearance)
        hoverLayer.opacity = 1
    }

    override func mouseExited(with event: NSEvent) {
        hoverLayer.opacity = 0
    }

    override func mouseDown(with event: NSEvent) {
        onClick?(self)
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let idle = idleColor(for: effectiveAppearance)
        dotLayer.backgroundColor = idle
        hoverLayer.backgroundColor = hoverColor(for: effectiveAppearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dotLayer.backgroundColor = idleColor(for: effectiveAppearance)
        hoverLayer.backgroundColor = hoverColor(for: effectiveAppearance)
    }

    func pulse(kind: Kind, summary: String) {
        let stamp = Self.timeFormatter.string(from: Date())
        toolTip = "CLI Activity — Last: \(summary) (\(stamp)) — click for inbox"

        let appearance = effectiveAppearance
        let idle = idleColor(for: appearance)
        dotLayer.removeAnimation(forKey: "rxColor")
        dotLayer.removeAnimation(forKey: "rxGlow")

        let activeColor: CGColor
        let keyTimes: [NSNumber]
        let opacities: [Float]
        let duration: CFTimeInterval
        let radius: CGFloat

        switch kind {
        case .read:
            activeColor = NSColor(hex: 0x7CC4FF).cgColor
            keyTimes = [0.0, 0.25, 1.0]
            opacities = [0.0, 0.78, 0.0]
            duration = 0.55
            radius = 4
        case .action:
            activeColor = FmgrTheme.cobalt.cgColor
            keyTimes = [0.0, 0.10, 0.22, 0.36, 0.48, 0.62, 0.74, 1.0]
            opacities = [0.0, 0.95, 0.08, 0.95, 0.08, 0.95, 0.12, 0.0]
            duration = 1.2
            radius = 5
        }

        let colors: [CGColor] = opacities.map { $0 > 0.2 ? activeColor : idle }
        dotLayer.shadowColor = activeColor
        dotLayer.shadowRadius = radius

        let colorAnim = CAKeyframeAnimation(keyPath: "backgroundColor")
        colorAnim.values = colors
        colorAnim.keyTimes = keyTimes
        colorAnim.duration = duration
        colorAnim.calculationMode = .linear

        let glowAnim = CAKeyframeAnimation(keyPath: "shadowOpacity")
        glowAnim.values = opacities
        glowAnim.keyTimes = keyTimes
        glowAnim.duration = duration
        glowAnim.calculationMode = .linear

        dotLayer.add(colorAnim, forKey: "rxColor")
        dotLayer.add(glowAnim, forKey: "rxGlow")
    }

    private func idleColor(for appearance: NSAppearance) -> CGColor {
        let match = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
        let isDark = match == .darkAqua || match == .vibrantDark
        return NSColor(white: isDark ? 1.0 : 0.0, alpha: isDark ? 0.16 : 0.15).cgColor
    }

    private func hoverColor(for appearance: NSAppearance) -> CGColor {
        let match = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
        let isDark = match == .darkAqua || match == .vibrantDark
        return NSColor(white: isDark ? 1.0 : 0.0, alpha: isDark ? 0.12 : 0.09).cgColor
    }
}
