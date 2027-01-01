import AppKit
import FmgrCore

/// Contents of the transfer progress popover.
@MainActor
final class TransferProgressView: NSView {
    private static let width: CGFloat = 280

    var onStop: (() -> Void)?
    private let titleLabel = NSTextField(labelWithString: "")
    private let positionLabel = NSTextField(labelWithString: "")
    private let nameLabel = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()
    private let bytesLabel = NSTextField(labelWithString: "")
    private let stopButton = NSButton(title: "Stop", target: nil, action: nil)

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 104))
        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        positionLabel.font = FmgrTheme.monoDigit(size: 11)
        positionLabel.textColor = FmgrTheme.secondaryInk
        nameLabel.font = .systemFont(ofSize: 11.5)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bytesLabel.font = FmgrTheme.monoDigit(size: 10.5)
        bytesLabel.textColor = FmgrTheme.secondaryInk

        bar.style = .bar
        bar.controlSize = .small
        bar.minValue = 0
        bar.maxValue = 1
        bar.setAccessibilityLabel("Transfer progress")

        stopButton.bezelStyle = .rounded
        stopButton.controlSize = .small
        stopButton.target = self
        stopButton.action = #selector(stopClicked)
        // Handled here as well, because a popover would otherwise take ⌘. as a request to close.
        stopButton.keyEquivalent = "."
        stopButton.keyEquivalentModifierMask = .command

        for sub in [titleLabel, positionLabel, nameLabel, bar, bytesLabel, stopButton] {
            sub.translatesAutoresizingMaskIntoConstraints = false
            addSubview(sub)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.width),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            positionLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            positionLabel.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
            nameLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            nameLabel.trailingAnchor.constraint(equalTo: positionLabel.trailingAnchor),
            nameLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 5),
            bar.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: positionLabel.trailingAnchor),
            bar.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 7),
            bytesLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            bytesLabel.centerYAnchor.constraint(equalTo: stopButton.centerYAnchor),
            bytesLabel.trailingAnchor.constraint(lessThanOrEqualTo: stopButton.leadingAnchor, constant: -8),
            stopButton.trailingAnchor.constraint(equalTo: positionLabel.trailingAnchor),
            stopButton.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 8),
            stopButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func show(_ snapshot: FileTransferCenter.Snapshot) {
        let progress = snapshot.progress
        let others = snapshot.otherCount
        titleLabel.stringValue = snapshot.isStopping ? "Stopping…" : progress.title(verb: snapshot.verb)
        positionLabel.stringValue = others > 0 ? "\(progress.positionText) (+\(others) more)" : progress.positionText
        nameLabel.stringValue = progress.currentName
        nameLabel.toolTip = progress.currentName
        bytesLabel.stringValue = progress.bytesText ?? ""

        // Stop always covers every running transfer, like the menu item.
        stopButton.title = others > 0 ? "Stop All" : "Stop"
        stopButton.toolTip = "\(stopButton.title) (⌘.)"
        stopButton.isEnabled = !snapshot.isStopping

        if let fraction = progress.fraction {
            if bar.isIndeterminate { bar.stopAnimation(nil) }
            bar.isIndeterminate = false
            bar.doubleValue = fraction
        } else {
            bar.isIndeterminate = true
            bar.startAnimation(nil)
        }
    }

    @objc private func stopClicked() { onStop?() }
}
