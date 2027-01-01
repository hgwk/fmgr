import AppKit

/// Shows the running transfer and closes by itself when the last one ends.
@MainActor
final class TransferProgressPopoverController: NSViewController, NSPopoverDelegate {
    private let popover = NSPopover()
    private let progressView = TransferProgressView()
    private var closedAt: ContinuousClock.Instant?

    init() {
        super.init(nibName: nil, bundle: nil)
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = self
        progressView.onStop = { FileTransferCenter.shared.cancelActiveTransfer() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(transfersDidChange), name: FileTransferCenter.didChange, object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func loadView() { view = progressView }

    func toggle(relativeTo anchor: NSView) {
        if popover.isShown { popover.close(); return }
        // The click that closes a transient popover also reaches its anchor and must not open it again.
        if let closedAt, closedAt.duration(to: .now) < .milliseconds(250) { return }
        guard let snapshot = FileTransferCenter.shared.snapshot else { return }
        progressView.show(snapshot)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
    }

    @objc private func transfersDidChange() {
        guard popover.isShown else { return }
        if let snapshot = FileTransferCenter.shared.snapshot { progressView.show(snapshot) } else { popover.close() }
    }

    func popoverWillClose(_ notification: Notification) { closedAt = .now }
}
