import AppKit

/// Status bar text that opens the transfer progress popover, but only while a transfer runs.
@MainActor
final class TransferStatusLabel: NSTextField {
    private lazy var progressPopover = TransferProgressPopoverController()
    private var opensProgress = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: FileTransferCenter.didChange, object: nil)
        guard window != nil else { return }
        NotificationCenter.default.addObserver(
            self, selector: #selector(transfersDidChange), name: FileTransferCenter.didChange, object: nil
        )
        transfersDidChange()
    }

    @objc private func transfersDidChange() {
        let isActive = FileTransferCenter.shared.snapshot != nil
        guard isActive != opensProgress else { return }
        opensProgress = isActive
        toolTip = isActive ? "Show transfer progress" : nil
        setAccessibilityRole(isActive ? .button : .staticText)
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        if opensProgress { addCursorRect(bounds, cursor: .pointingHand) } else { super.resetCursorRects() }
    }

    override func mouseDown(with event: NSEvent) {
        if opensProgress { progressPopover.toggle(relativeTo: self) } else { super.mouseDown(with: event) }
    }

    override func accessibilityPerformPress() -> Bool {
        guard opensProgress else { return false }
        progressPopover.toggle(relativeTo: self)
        return true
    }
}
