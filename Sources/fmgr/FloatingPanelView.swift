import AppKit

/// Frosted translucent floating glass card layered directly over the single full-window glass backdrop.
/// Shadow is drawn via an outer-only masked layer so the shadow never muddies the translucent interior.
@MainActor
final class FloatingPanelView: NSView {
    enum Edge {
        case left
        case right
    }

    private let shadowHost = NSView()
    private let shadowLayer = CALayer()
    private let shadowCutoutMask = CAShapeLayer()
    private let glassCard = NSView()
    private let edge: Edge

    init(edge: Edge) {
        self.edge = edge
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    var contentContainer: NSView { glassCard }

    private func setup() {
        wantsLayer = true
        shadowHost.wantsLayer = true
        shadowHost.layer?.masksToBounds = false
        shadowHost.translatesAutoresizingMaskIntoConstraints = false

        shadowCutoutMask.fillRule = .evenOdd
        shadowLayer.masksToBounds = false
        shadowLayer.mask = shadowCutoutMask
        shadowHost.layer?.addSublayer(shadowLayer)

        glassCard.wantsLayer = true
        glassCard.layer?.cornerRadius = 12
        glassCard.layer?.masksToBounds = true
        glassCard.translatesAutoresizingMaskIntoConstraints = false

        addSubview(shadowHost)
        shadowHost.addSubview(glassCard)

        let leading: CGFloat = edge == .left ? 8 : 6
        let trailing: CGFloat = edge == .left ? -6 : -8

        NSLayoutConstraint.activate([
            shadowHost.leadingAnchor.constraint(equalTo: leadingAnchor, constant: leading),
            shadowHost.trailingAnchor.constraint(equalTo: trailingAnchor, constant: trailing),
            shadowHost.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            shadowHost.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            glassCard.leadingAnchor.constraint(equalTo: shadowHost.leadingAnchor),
            glassCard.trailingAnchor.constraint(equalTo: shadowHost.trailingAnchor),
            glassCard.topAnchor.constraint(equalTo: shadowHost.topAnchor),
            glassCard.bottomAnchor.constraint(equalTo: shadowHost.bottomAnchor),
        ])
    }

    override func layout() {
        super.layout()
        let rect = shadowHost.bounds
        shadowLayer.frame = rect
        let cardPath = CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil)
        shadowLayer.shadowPath = cardPath

        let outer = CGMutablePath()
        outer.addRect(rect.insetBy(dx: -40, dy: -40))
        outer.addPath(cardPath)
        shadowCutoutMask.frame = rect
        shadowCutoutMask.path = outer
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let appearance = effectiveAppearance
        let match = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
        let isDark = match == .darkAqua || match == .vibrantDark

        layer?.backgroundColor = NSColor.clear.cgColor
        glassCard.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.floatingGlassFill, for: appearance)
        FmgrTheme.applyHairlineBorder(
            glassCard.layer,
            cornerRadius: 12,
            color: FmgrTheme.hairlineStrong,
            borderWidth: 0.5,
            appearance: appearance
        )

        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowOpacity = isDark ? 0.18 : 0.07
        shadowLayer.shadowRadius = 6
        shadowLayer.shadowOffset = CGSize(width: 0, height: -1)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

/// NSSplitViewController with transparent dividers so floating cards and canvas share one glass layer.
@MainActor
final class FloatingHostSplitViewController: NSSplitViewController {
    var onDoubleClickDivider: ((Int) -> Void)?

    override func loadView() {
        let clearSplitView = ClearDividerSplitView()
        clearSplitView.onDoubleClickDivider = { [weak self] index in self?.onDoubleClickDivider?(index) }
        splitView = clearSplitView
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.wantsLayer = true
        super.loadView()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        splitView.wantsLayer = true
        splitView.dividerStyle = .thin
        splitView.layer?.backgroundColor = NSColor.clear.cgColor
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        splitView.layer?.backgroundColor = NSColor.clear.cgColor
    }
}

@MainActor
private final class ClearDividerSplitView: ResettableSplitView {
    override var dividerColor: NSColor { .clear }
    override func drawDivider(in rect: NSRect) {}
}
