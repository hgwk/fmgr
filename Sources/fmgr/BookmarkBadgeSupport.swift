import AppKit
import FmgrCore

struct BookmarkBadgeState: Equatable {
    let markTag: String?
}

@MainActor
enum BookmarkBadgeSupport {
    static func markColor(for tag: String) -> NSColor {
        switch BookmarkMark.normalizeTag(tag) ?? tag {
        case "active": return FmgrTheme.cobalt
        case "hold", "paused", "warn": return SettingsEnvironment.warningColor
        case "done", "ok": return SettingsEnvironment.positiveColor
        default: return FmgrTheme.secondaryInk
        }
    }

    static func tintColor(for backgroundStyle: NSView.BackgroundStyle) -> NSColor {
        backgroundStyle == .emphasized
            ? NSColor.white.withAlphaComponent(0.95)
            : FmgrTheme.cobalt.withAlphaComponent(0.88)
    }

    static func badgeStates(for workspace: WorkspaceState) -> [String: BookmarkBadgeState] {
        var result: [String: BookmarkBadgeState] = [:]
        for path in workspace.pinnedFolders {
            let key = RecentChangeTracker.canonicalKey(path)
            result[key] = BookmarkBadgeState(markTag: workspace.bookmarkMark(for: path)?.tag)
        }
        return result
    }
}

/// Compact reusable `[star.fill] [6x6 mark dot]` indicator for List, Column, and Grid views.
@MainActor
final class BookmarkIndicatorView: NSView {
    private let starView = NSImageView()
    private let markDot = NSView()
    private let starSize: CGFloat
    private var starWidthConstraint: NSLayoutConstraint!
    private var dotWidthConstraint: NSLayoutConstraint!
    private var dotGapConstraint: NSLayoutConstraint!
    private var currentState: BookmarkBadgeState?
    private var currentBackgroundStyle: NSView.BackgroundStyle = .normal

    init(pointSize: CGFloat = 9.5) {
        self.starSize = pointSize + 1.5
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)

        starView.image = NSImage(systemSymbolName: "star.fill", accessibilityDescription: "Bookmarked")
        starView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
        starView.setContentHuggingPriority(.required, for: .horizontal)
        starView.setContentCompressionResistancePriority(.required, for: .horizontal)
        starView.translatesAutoresizingMaskIntoConstraints = false

        markDot.wantsLayer = true
        markDot.layer?.cornerRadius = 3
        markDot.translatesAutoresizingMaskIntoConstraints = false

        addSubview(starView)
        addSubview(markDot)
        starWidthConstraint = starView.widthAnchor.constraint(equalToConstant: 0)
        dotWidthConstraint = markDot.widthAnchor.constraint(equalToConstant: 0)
        dotGapConstraint = starView.trailingAnchor.constraint(equalTo: markDot.leadingAnchor, constant: 0)
        NSLayoutConstraint.activate([
            starView.leadingAnchor.constraint(equalTo: leadingAnchor),
            starView.centerYAnchor.constraint(equalTo: centerYAnchor),
            starWidthConstraint,
            starView.heightAnchor.constraint(equalToConstant: pointSize + 2.5),
            dotGapConstraint,
            markDot.centerYAnchor.constraint(equalTo: centerYAnchor),
            markDot.trailingAnchor.constraint(equalTo: trailingAnchor),
            dotWidthConstraint,
            markDot.heightAnchor.constraint(equalToConstant: 6),
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    @discardableResult
    func configure(state: BookmarkBadgeState?, backgroundStyle: NSView.BackgroundStyle = .normal) -> CGFloat {
        currentState = state
        currentBackgroundStyle = backgroundStyle
        guard let state else {
            isHidden = true; toolTip = nil
            starWidthConstraint.constant = 0
            markDot.isHidden = true; dotWidthConstraint.constant = 0; dotGapConstraint.constant = 0
            return 0
        }
        isHidden = false
        starWidthConstraint.constant = starSize
        if let tag = state.markTag, !tag.isEmpty {
            let cap = tag.capitalized
            toolTip = "Bookmarked · \(cap)"
            starView.setAccessibilityLabel("Bookmarked, \(cap)")
            markDot.isHidden = false
            dotWidthConstraint.constant = 6
            dotGapConstraint.constant = -3
            refreshColors()
            return starSize + 3 + 6
        }
        toolTip = "Bookmarked"
        starView.setAccessibilityLabel("Bookmarked")
        markDot.isHidden = true
        dotWidthConstraint.constant = 0
        dotGapConstraint.constant = 0
        refreshColors()
        return starSize
    }

    func updateBackgroundStyle(_ style: NSView.BackgroundStyle) {
        currentBackgroundStyle = style
        refreshColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        let app = effectiveAppearance
        let isEmphasized = currentBackgroundStyle == .emphasized
        starView.contentTintColor = BookmarkBadgeSupport.tintColor(for: currentBackgroundStyle)
        guard let tag = currentState?.markTag, !tag.isEmpty else { return }
        if isEmphasized && tag == "active" {
            markDot.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.95).cgColor
            markDot.layer?.borderWidth = 0
        } else {
            markDot.layer?.backgroundColor = FmgrTheme.cgColor(BookmarkBadgeSupport.markColor(for: tag), for: app)
            markDot.layer?.borderWidth = isEmphasized ? 1.0 : 0
            markDot.layer?.borderColor = isEmphasized ? NSColor.white.withAlphaComponent(0.9).cgColor : nil
        }
    }
}

extension PaneViewController {
    func syncBookmarkedKeys(from workspace: WorkspaceState) {
        let states = BookmarkBadgeSupport.badgeStates(for: workspace)
        listVC.setBookmarkStates(states)
        columnVC.setBookmarkStates(states)
        gridVC.setBookmarkStates(states)
    }
}
