import AppKit
import FmgrCore

/// Find/replace, prefix/suffix, sequence, version, and date controls for the Batch Rename sheet's `Rules` mode.
@MainActor
final class BatchRenameRulesView: NSView, NSTextFieldDelegate {
    var onChange: (() -> Void)?

    let findField = NSTextField()
    private let replaceField = NSTextField()
    private let regexCheck = NSButton(checkboxWithTitle: "Regex", target: nil, action: nil)
    private let prefixField = NSTextField()
    private let suffixField = NSTextField()
    private let seqCheck = NSButton(checkboxWithTitle: "Sequence", target: nil, action: nil)
    private let seqStartField = NSTextField(string: "1")
    private let seqPadField = NSTextField(string: "2")
    private let seqPrefixField = NSTextField(string: "_")
    private let bumpCheck = NSButton(checkboxWithTitle: "Bump version (_v01 → _v02)", target: nil, action: nil)
    private let dateCheck = NSButton(checkboxWithTitle: "Prepend date (YYYYMMDD_)", target: nil, action: nil)

    var rule: BatchRenameRule {
        BatchRenameRule(
            find: findField.stringValue,
            replace: replaceField.stringValue,
            useRegex: regexCheck.state == .on,
            prefix: prefixField.stringValue,
            suffix: suffixField.stringValue,
            sequenceEnabled: seqCheck.state == .on,
            sequenceStart: Int(seqStartField.stringValue) ?? 1,
            sequencePadding: max(1, Int(seqPadField.stringValue) ?? 2),
            sequencePrefix: seqPrefixField.stringValue,
            bumpVersion: bumpCheck.state == .on,
            prependDate: dateCheck.state == .on
        )
    }

    init() {
        super.init(frame: .zero)
        buildUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    private func buildUI() {
        findField.placeholderString = "Find"
        replaceField.placeholderString = "Replace"
        prefixField.placeholderString = "Prefix"
        suffixField.placeholderString = "Suffix (before ext)"
        seqStartField.alignment = .right; seqPadField.alignment = .right
        for field in [findField, replaceField, prefixField, suffixField, seqStartField, seqPadField, seqPrefixField] {
            field.delegate = self
            field.font = .systemFont(ofSize: 12)
        }
        for field in [findField, replaceField, prefixField, suffixField] {
            field.setContentHuggingPriority(.defaultLow, for: .horizontal)
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        findField.setAccessibilityLabel("Find text"); replaceField.setAccessibilityLabel("Replace text")
        prefixField.setAccessibilityLabel("Filename prefix"); suffixField.setAccessibilityLabel("Filename suffix")
        seqStartField.setAccessibilityLabel("Sequence start number"); seqPadField.setAccessibilityLabel("Sequence digit padding")
        seqPrefixField.setAccessibilityLabel("Sequence separator")
        for check in [regexCheck, seqCheck, bumpCheck, dateCheck] {
            check.target = self; check.action = #selector(controlChanged)
            check.font = .systemFont(ofSize: 12)
            check.setContentHuggingPriority(.required, for: .horizontal)
            check.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        seqStartField.widthAnchor.constraint(equalToConstant: 44).isActive = true
        seqPadField.widthAnchor.constraint(equalToConstant: 36).isActive = true
        seqPrefixField.widthAnchor.constraint(equalToConstant: 36).isActive = true
        for field in [seqStartField, seqPadField, seqPrefixField] {
            field.setContentHuggingPriority(.required, for: .horizontal)
            field.setContentCompressionResistancePriority(.required, for: .horizontal)
        }

        let row1 = hStack([labeled("Find", findField), labeled("Replace", replaceField), regexCheck], spacing: 10)
        let row2 = hStack([labeled("Prefix", prefixField), labeled("Suffix", suffixField)], spacing: 10)
        let row3 = hStack([seqCheck, labeled("Start", seqStartField), labeled("Pad", seqPadField), labeled("Sep", seqPrefixField)], spacing: 10)
        let row4 = hStack([bumpCheck, dateCheck], spacing: 18)

        let form = NSStackView(views: [row1, row2, row3, row4])
        form.orientation = .vertical
        form.alignment = .leading
        form.spacing = 9
        form.translatesAutoresizingMaskIntoConstraints = false
        addSubview(form)
        NSLayoutConstraint.activate([
            form.leadingAnchor.constraint(equalTo: leadingAnchor),
            form.trailingAnchor.constraint(equalTo: trailingAnchor),
            form.topAnchor.constraint(equalTo: topAnchor),
            form.bottomAnchor.constraint(equalTo: bottomAnchor),
            row1.widthAnchor.constraint(equalTo: form.widthAnchor),
            row2.widthAnchor.constraint(equalTo: form.widthAnchor),
            findField.widthAnchor.constraint(equalTo: replaceField.widthAnchor),
            prefixField.widthAnchor.constraint(equalTo: suffixField.widthAnchor),
        ])
    }

    private func labeled(_ title: String, _ field: NSTextField) -> NSStackView {
        let lbl = NSTextField(labelWithString: title)
        lbl.font = .systemFont(ofSize: 11.5, weight: .medium)
        lbl.textColor = .secondaryLabelColor
        lbl.setContentHuggingPriority(.required, for: .horizontal)
        lbl.setContentCompressionResistancePriority(.required, for: .horizontal)
        return hStack([lbl, field], spacing: 6)
    }

    private func hStack(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let s = NSStackView(views: views)
        s.orientation = .horizontal; s.alignment = .centerY; s.spacing = spacing
        return s
    }

    func controlTextDidChange(_ obj: Notification) { onChange?() }
    @objc private func controlChanged() { onChange?() }
}
