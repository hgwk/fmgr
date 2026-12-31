import AppKit

/// Plain-text editor for the Batch Rename sheet's `Names` mode: one filename per line.
@MainActor
final class BatchRenameNamesView: NSView, NSTextViewDelegate {
    var onChange: (() -> Void)?
    var onCommit: (() -> Void)? {
        get { textView.onCommit }
        set { textView.onCommit = newValue }
    }
    var onCancel: (() -> Void)? {
        get { textView.onCancel }
        set { textView.onCancel = newValue }
    }

    let textView: BatchRenameNamesTextView

    var text: String {
        get { textView.string }
        set {
            textView.string = newValue
            textView.undoManager?.removeAllActions(withTarget: textView)
            textView.setSelectedRange(NSRange(location: 0, length: 0))
        }
    }

    init() {
        textView = BatchRenameNamesTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 150))
        super.init(frame: .zero)

        let unbounded = CGFloat.greatestFiniteMagnitude
        textView.delegate = self
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.textContainerInset = NSSize(width: 2, height: 5)
        textView.setAccessibilityLabel("New filenames, one per line")

        // One filename always stays on one visual line; long names scroll sideways.
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: unbounded, height: unbounded)
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.size = NSSize(width: unbounded, height: unbounded)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.documentView = textView

        let hint = NSTextField(labelWithString: "One name per line, in the order shown below. Press ⌘↩ to rename.")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor

        for sub in [scroll, hint] {
            sub.translatesAutoresizingMaskIntoConstraints = false
            addSubview(sub)
        }
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.heightAnchor.constraint(equalToConstant: 164),
            hint.leadingAnchor.constraint(equalTo: leadingAnchor),
            hint.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            hint.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 5),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        // NSTextView does not send textDidChange for undo and redo.
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(undoManagerChanged), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func textDidChange(_ notification: Notification) { onChange?() }

    @objc private func undoManagerChanged(_ notification: Notification) {
        guard let manager = textView.undoManager, notification.object as? UndoManager === manager else { return }
        onChange?()
    }
}

/// Return adds a line, ⌘Return renames, Esc cancels, and Tab moves focus instead of typing a tab.
@MainActor
final class BatchRenameNamesTextView: NSTextView {
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if event.type == .keyDown, isReturn, mods == .command, !isHiddenOrHasHiddenAncestor {
            onCommit?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { onCancel?() }
    override func insertTab(_ sender: Any?) { window?.selectNextKeyView(sender) }
    override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(sender) }
}
