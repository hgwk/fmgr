import AppKit
import FmgrCore

/// Tiny cobalt neon underglow indicator shared by chrome toolbar toggles and the view-mode switch.
@MainActor
private final class MiniNeonUnderglow: NSView {
    private let bloomLayer = CAGradientLayer()
    private let bloomMask = CAGradientLayer()
    private let lineLayer = CAGradientLayer()
    private var isActive = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        bloomLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        bloomLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        bloomMask.startPoint = CGPoint(x: 0.0, y: 0.5)
        bloomMask.endPoint = CGPoint(x: 1.0, y: 0.5)
        bloomMask.colors = [NSColor.clear.cgColor, NSColor.white.cgColor, NSColor.white.cgColor, NSColor.clear.cgColor]
        bloomMask.locations = [0.0, 0.25, 0.75, 1.0]
        bloomLayer.mask = bloomMask
        lineLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        lineLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        lineLayer.cornerRadius = 0.75
        layer?.addSublayer(bloomLayer)
        layer?.addSublayer(lineLayer)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    nonisolated override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func setActive(_ active: Bool, appearance: NSAppearance) {
        isActive = active
        isHidden = !active
        guard active else { return }
        let cobalt = FmgrTheme.activePaneLED
        let c100 = FmgrTheme.cgColor(cobalt, for: appearance)
        let c0 = FmgrTheme.cgColor(cobalt.withAlphaComponent(0), for: appearance)
        bloomLayer.colors = [FmgrTheme.cgColor(cobalt.withAlphaComponent(0.32), for: appearance), c0]
        lineLayer.colors = [c0, c100, c100, c0]
        lineLayer.locations = [0.0, 0.20, 0.80, 1.0]
        lineLayer.shadowColor = c100
        lineLayer.shadowRadius = 4.5
        lineLayer.shadowOpacity = 0.8
        lineLayer.shadowOffset = .zero
    }

    override func layout() {
        super.layout()
        bloomLayer.frame = bounds
        bloomMask.frame = bloomLayer.bounds
        lineLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1.5)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        setActive(isActive, appearance: effectiveAppearance)
    }
}

/// Chrome toolbar toggle button displaying a soft bottom neon glow instead of flat blue tinting.
@MainActor
final class ChromeNeonToggleButton: NSButton {
    private let glow = MiniNeonUnderglow()
    private var isOn = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .toolbar
        symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        contentTintColor = FmgrTheme.secondaryInk
        translatesAutoresizingMaskIntoConstraints = false
        glow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glow)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28),
            heightAnchor.constraint(equalToConstant: 28),
            glow.centerXAnchor.constraint(equalTo: centerXAnchor),
            glow.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
            glow.widthAnchor.constraint(equalToConstant: 18),
            glow.heightAnchor.constraint(equalToConstant: 9),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func setActive(_ active: Bool) {
        isOn = active
        contentTintColor = active ? FmgrTheme.accentText : FmgrTheme.secondaryInk
        glow.setActive(active, appearance: effectiveAppearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        glow.setActive(isOn, appearance: effectiveAppearance)
    }
}

/// Subtle translucent List/Column/Grid switch replacing the bright blue NSSegmentedControl fill.
@MainActor
final class NeonViewModeSwitch: NSView {
    private let listButton = NSButton()
    private let columnButton = NSButton()
    private let gridButton = NSButton()
    private let listGlow = MiniNeonUnderglow()
    private let columnGlow = MiniNeonUnderglow()
    private let gridGlow = MiniNeonUnderglow()
    private var mode: ViewMode = .list
    var onSelectMode: ((ViewMode) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        toolTip = "List (⌥⌘2) / Columns (⌥⌘3) / Grid (⌥⌘4)"
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)

        setupSegment(listButton, glow: listGlow, symbol: "list.bullet", label: "List View", action: #selector(listClicked))
        setupSegment(columnButton, glow: columnGlow, symbol: "rectangle.split.3x1", label: "Column View", action: #selector(columnClicked))
        setupSegment(gridButton, glow: gridGlow, symbol: "square.grid.2x2", label: "Grid View", action: #selector(gridClicked))

        let stack = NSStackView(views: [listButton, columnButton, gridButton])
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setMode(.list)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func setMode(_ newMode: ViewMode) {
        mode = newMode
        let isList = newMode == .list
        let isColumn = newMode == .column
        let isGrid = newMode == .grid
        listButton.contentTintColor = isList ? FmgrTheme.accentText : FmgrTheme.secondaryInk
        columnButton.contentTintColor = isColumn ? FmgrTheme.accentText : FmgrTheme.secondaryInk
        gridButton.contentTintColor = isGrid ? FmgrTheme.accentText : FmgrTheme.secondaryInk
        listGlow.setActive(isList, appearance: effectiveAppearance)
        columnGlow.setActive(isColumn, appearance: effectiveAppearance)
        gridGlow.setActive(isGrid, appearance: effectiveAppearance)
    }

    private func setupSegment(_ button: NSButton, glow: MiniNeonUnderglow, symbol: String, label: String, action: Selector) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
        button.isBordered = false
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        glow.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(glow)
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 28),
            button.heightAnchor.constraint(equalToConstant: 24),
            glow.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            glow.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            glow.widthAnchor.constraint(equalToConstant: 18),
            glow.heightAnchor.constraint(equalToConstant: 9),
        ])
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let appearance = effectiveAppearance
        layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.wellFill, for: appearance)
        FmgrTheme.applyHairlineBorder(layer, cornerRadius: 7, color: FmgrTheme.hairline, borderWidth: 0.5, appearance: appearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        setMode(mode)
    }

    @objc private func listClicked() { onSelectMode?(.list) }
    @objc private func columnClicked() { onSelectMode?(.column) }
    @objc private func gridClicked() { onSelectMode?(.grid) }
}

/// Nav button (`<` / `>`) supporting right-click and press-and-hold (0.35s) tab history dropdown menus.
@MainActor
final class HistoryNavButton: NSButton {
    var entriesProvider: (() -> [(index: Int, path: String)])?
    var onSelectIndex: ((Int) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let press = NSPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        press.minimumPressDuration = 0.35
        press.allowableMovement = 8
        addGestureRecognizer(press)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        buildHistoryMenu()
    }

    @objc private func handleLongPress(_ recognizer: NSPressGestureRecognizer) {
        guard recognizer.state == .began, let menu = buildHistoryMenu() else { return }
        isHighlighted = false
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -2), in: self)
    }

    private func buildHistoryMenu() -> NSMenu? {
        guard let items = entriesProvider?(), !items.isEmpty else { return nil }
        let menu = NSMenu()
        let folderIcon = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular))
        for entry in items {
            let item = MenuActionItem(title: DirectoryHistory.displayTitle(for: entry.path)) { [weak self] in
                self?.onSelectIndex?(entry.index)
            }
            item.toolTip = VisitHistory.compactPath(entry.path)
            item.image = folderIcon
            menu.addItem(item)
        }
        return menu
    }
}
