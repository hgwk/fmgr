import AppKit
import FmgrCore

@MainActor
final class TopTabItemView: NSView, NSDraggingSource {
    let tab: TabState
    let paneIndex: Int
    let isActive: Bool
    private let canClose: Bool
    private let isAwayFromPin: Bool

    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let closeButton = NonDraggingButton()
    private let resetPinButton = NonDraggingButton()
    private let neonGlow = TopTabNeonUnderglow()
    private var isHovered = false
    private var isDropTargeted = false
    private var tracking: NSTrackingArea?
    private var mouseDownPoint: NSPoint?
    private var didStartDrag = false

    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?
    var onResetPin: (() -> Void)?
    var onDropFiles: (([URL], URL, DropAction) -> Void)?
    var menuProvider: (() -> NSMenu)?

    override var mouseDownCanMoveWindow: Bool { false }

    init(
        tab: TabState,
        paneIndex: Int,
        isActive: Bool,
        canClose: Bool
    ) {
        self.tab = tab
        self.paneIndex = paneIndex
        self.isActive = isActive
        self.canClose = canClose
        self.isAwayFromPin = tab.isPinned && !tab.isAtPinnedHome
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    private func setup() {
        wantsLayer = true
        layer?.masksToBounds = false
        translatesAutoresizingMaskIntoConstraints = false
        registerForDraggedTypes([.fileURL])

        let pinHome = tab.effectivePinnedPath ?? tab.currentPath
        let hintSuffix = paneIndex < 8 ? "  (⌘\(paneIndex + 1))" : ""
        let showPinnedHomeIcon = tab.isPinned && !isAwayFromPin
        if showPinnedHomeIcon {
            toolTip = "Pinned: \(pinHome)\(hintSuffix)"
        } else if tab.isPinned && isAwayFromPin {
            toolTip = "Pinned to \(pinHome) · Viewing \(tab.currentPath)\(hintSuffix)"
        } else {
            toolTip = "\(tab.currentPath)\(hintSuffix)"
        }

        iconView.image = NSImage(systemSymbolName: showPinnedHomeIcon ? "pin.fill" : "folder", accessibilityDescription: tab.title)
        iconView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
        iconView.contentTintColor = showPinnedHomeIcon
            ? FmgrTheme.cobalt
            : (isActive ? FmgrTheme.accentText : FmgrTheme.secondaryInk)
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleField.stringValue = tab.title
        titleField.font = .systemFont(ofSize: 11.5, weight: isActive ? .semibold : .regular)
        titleField.textColor = isActive ? .labelColor : .secondaryLabelColor
        titleField.lineBreakMode = .byTruncatingMiddle
        titleField.maximumNumberOfLines = 1
        titleField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleField.translatesAutoresizingMaskIntoConstraints = false

        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close Tab")
        closeButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 8.5, weight: .semibold)
        closeButton.isBordered = false
        closeButton.contentTintColor = FmgrTheme.secondaryInk
        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.isHidden = !canClose || tab.isPinned || !isActive
        closeButton.translatesAutoresizingMaskIntoConstraints = false

        resetPinButton.image = NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "Return to Pinned Folder")
        resetPinButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        resetPinButton.isBordered = false
        resetPinButton.contentTintColor = FmgrTheme.secondaryInk
        resetPinButton.toolTip = "Return to pinned folder: \(DirectoryHistory.displayTitle(for: pinHome))"
        resetPinButton.target = self
        resetPinButton.action = #selector(resetPinClicked)
        resetPinButton.isHidden = !isAwayFromPin || !isActive
        resetPinButton.translatesAutoresizingMaskIntoConstraints = false

        neonGlow.translatesAutoresizingMaskIntoConstraints = false
        neonGlow.setActive(isActive, appearance: effectiveAppearance)

        addSubview(neonGlow)
        addSubview(iconView)
        addSubview(titleField)
        addSubview(closeButton)
        addSubview(resetPinButton)

        let trailingReserve = (canClose && !tab.isPinned) || isAwayFromPin
        let minWidth: CGFloat = tab.isPinned ? 76 : 96
        let maxWidth: CGFloat = tab.isPinned ? 132 : 204
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 28),
            widthAnchor.constraint(greaterThanOrEqualToConstant: minWidth),
            widthAnchor.constraint(lessThanOrEqualToConstant: maxWidth),

            neonGlow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            neonGlow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            neonGlow.bottomAnchor.constraint(equalTo: bottomAnchor),
            neonGlow.heightAnchor.constraint(equalToConstant: 10),

            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 13),

            titleField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            titleField.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleField.trailingAnchor.constraint(equalTo: trailingReserve ? closeButton.leadingAnchor : trailingAnchor, constant: trailingReserve ? -4 : -10),

            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
            closeButton.heightAnchor.constraint(equalToConstant: 16),

            resetPinButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            resetPinButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            resetPinButton.widthAnchor.constraint(equalToConstant: 16),
            resetPinButton.heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    nonisolated override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let appearance = effectiveAppearance
        layer?.cornerRadius = 8
        if isDropTargeted {
            layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobaltSoft, for: appearance)
            layer?.borderWidth = 1
            layer?.borderColor = FmgrTheme.cgColor(FmgrTheme.cobalt, for: appearance)
        } else if isActive {
            layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.tabActiveFill, for: appearance)
            layer?.borderWidth = 0.5
            layer?.borderColor = FmgrTheme.cgColor(FmgrTheme.hairline, for: appearance)
        } else if isHovered {
            layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.tabHoverFill, for: appearance)
            layer?.borderWidth = 0
        } else {
            layer?.backgroundColor = NSColor.clear.cgColor
            layer?.borderWidth = 0
        }
        neonGlow.setActive(isActive, appearance: appearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        if isAwayFromPin { resetPinButton.isHidden = false }
        else if canClose && !tab.isPinned { closeButton.isHidden = false }
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        resetPinButton.isHidden = !isAwayFromPin || !isActive
        closeButton.isHidden = !canClose || tab.isPinned || !isActive
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didStartDrag = false
        onSelect?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let start = mouseDownPoint else { return }
        let current = convert(event.locationInWindow, from: nil)
        guard hypot(current.x - start.x, current.y - start.y) >= 4 else { return }
        didStartDrag = true

        let item = NSPasteboardItem()
        item.setString(tab.id.uuidString, forType: TopTabStripView.tabDragType)
        let draggingItem = NSDraggingItem(pasteboardWriter: item)
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: rep)
            let img = NSImage(size: bounds.size)
            img.addRepresentation(rep)
            draggingItem.setDraggingFrame(bounds, contents: img)
        } else {
            draggingItem.setDraggingFrame(bounds, contents: NSImage(size: bounds.size))
        }
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2, canClose, !tab.isPinned { onClose?() }
        else { super.otherMouseDown(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if sender.draggingPasteboard.availableType(from: [TopTabStripView.tabDragType]) != nil { return [] }
        guard let proposal = FileDropHandler.validate(info: sender, destinationURL: URL(fileURLWithPath: tab.currentPath)) else { return [] }
        isDropTargeted = true; needsDisplay = true
        return proposal.operation
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if sender.draggingPasteboard.availableType(from: [TopTabStripView.tabDragType]) != nil { return [] }
        guard let proposal = FileDropHandler.validate(info: sender, destinationURL: URL(fileURLWithPath: tab.currentPath)) else {
            isDropTargeted = false; needsDisplay = true; return []
        }
        return proposal.operation
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        isDropTargeted = false; needsDisplay = true
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        isDropTargeted = false; needsDisplay = true
        guard let proposal = FileDropHandler.validate(info: sender, destinationURL: URL(fileURLWithPath: tab.currentPath)) else { return false }
        onDropFiles?(proposal.sources, proposal.destination, proposal.action)
        return true
    }

    @objc private func closeClicked() { onClose?() }
    @objc private func resetPinClicked() { onResetPin?() }
}

@MainActor
private final class NonDraggingButton: NSButton {
    override var mouseDownCanMoveWindow: Bool { false }
}
