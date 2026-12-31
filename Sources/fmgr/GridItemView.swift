import AppKit
import FmgrCore
@preconcurrency import QuickLookThumbnailing

@MainActor
private enum GridThumbnailCache {
    static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 256
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()
}

@MainActor
final class GridItemView: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("GridItemView")

    private let cardLayerView = NSView()
    private let thumbContainer = NSView()
    let thumbView = NSImageView()
    private var thumbWidthConstraint: NSLayoutConstraint!
    private var thumbHeightConstraint: NSLayoutConstraint!
    private static let maxThumbBox = CGSize(width: 80, height: 72)
    let nameLabel = NSTextField(wrappingLabelWithString: "")
    private let changeDot = NSView()
    private let lockBadge = NSImageView()
    private let bookmarkBadge = BookmarkIndicatorView(pointSize: 10)
    private let cloudBadge = NSImageView()
    private let tagDots = FinderTagDotsView()
    private var tagTrailingConstraint: NSLayoutConstraint!
    private let versionButton = NSButton()
    private let diffLabel = NSTextField(labelWithString: "")

    /// The file shown now; `nil` while the item waits in the reuse queue.
    private(set) var currentEntry: FileEntry?
    private var loadGeneration = 0
    private var pendingRequest: QLThumbnailGenerator.Request?
    private var isShowingRealThumbnail = false

    var onDoubleClick: (() -> Void)?
    var onToggleVersionStack: (() -> Void)?

    override func loadView() {
        let root = GridItemRootView()
        root.onDoubleClick = { [weak self] in self?.onDoubleClick?() }
        root.onAppearanceChange = { [weak self] in self?.applyThumbnailBorder() }
        root.wantsLayer = true

        cardLayerView.wantsLayer = true
        cardLayerView.translatesAutoresizingMaskIntoConstraints = false

        thumbContainer.translatesAutoresizingMaskIntoConstraints = false
        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbView.imageAlignment = .alignCenter
        thumbView.wantsLayer = true
        thumbView.translatesAutoresizingMaskIntoConstraints = false
        thumbWidthConstraint = thumbView.widthAnchor.constraint(equalToConstant: 64)
        thumbHeightConstraint = thumbView.heightAnchor.constraint(equalToConstant: 64)

        nameLabel.font = .systemFont(ofSize: 11, weight: .regular)
        nameLabel.textColor = .labelColor
        nameLabel.alignment = .center
        nameLabel.maximumNumberOfLines = 2
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.cell?.truncatesLastVisibleLine = true
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        changeDot.wantsLayer = true
        changeDot.layer?.cornerRadius = 2.5
        changeDot.layer?.backgroundColor = FmgrTheme.cobalt.cgColor
        changeDot.isHidden = true
        changeDot.translatesAutoresizingMaskIntoConstraints = false

        lockBadge.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Locked")
        lockBadge.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        lockBadge.contentTintColor = .systemOrange
        lockBadge.isHidden = true
        lockBadge.translatesAutoresizingMaskIntoConstraints = false

        cloudBadge.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)
        cloudBadge.contentTintColor = FmgrTheme.secondaryInk
        cloudBadge.isHidden = true
        cloudBadge.translatesAutoresizingMaskIntoConstraints = false

        versionButton.isBordered = false
        versionButton.font = FmgrTheme.monoDigit(size: 9, weight: .semibold)
        versionButton.contentTintColor = FmgrTheme.accentText
        versionButton.alignment = .center
        versionButton.wantsLayer = true
        versionButton.layer?.cornerRadius = 4
        versionButton.layer?.backgroundColor = FmgrTheme.cobalt.withAlphaComponent(0.18).cgColor
        versionButton.target = self
        versionButton.action = #selector(versionClicked)
        versionButton.isHidden = true
        versionButton.translatesAutoresizingMaskIntoConstraints = false

        diffLabel.font = FmgrTheme.monoDigit(size: 9.5, weight: .bold)
        diffLabel.alignment = .center
        diffLabel.isHidden = true
        diffLabel.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(cardLayerView)
        thumbContainer.addSubview(thumbView)
        for sub in [thumbContainer, nameLabel, changeDot, lockBadge, bookmarkBadge, cloudBadge, tagDots, versionButton, diffLabel] { cardLayerView.addSubview(sub) }

        tagTrailingConstraint = tagDots.trailingAnchor.constraint(equalTo: cardLayerView.trailingAnchor, constant: -5)
        NSLayoutConstraint.activate([
            tagTrailingConstraint, tagDots.centerYAnchor.constraint(equalTo: changeDot.centerYAnchor),
            cardLayerView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 2),
            cardLayerView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -2),
            cardLayerView.topAnchor.constraint(equalTo: root.topAnchor, constant: 2),
            cardLayerView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -2),
            thumbContainer.centerXAnchor.constraint(equalTo: cardLayerView.centerXAnchor),
            thumbContainer.topAnchor.constraint(equalTo: cardLayerView.topAnchor, constant: 10),
            thumbContainer.widthAnchor.constraint(equalToConstant: Self.maxThumbBox.width),
            thumbContainer.heightAnchor.constraint(equalToConstant: Self.maxThumbBox.height),
            thumbView.centerXAnchor.constraint(equalTo: thumbContainer.centerXAnchor),
            thumbView.centerYAnchor.constraint(equalTo: thumbContainer.centerYAnchor),
            thumbWidthConstraint, thumbHeightConstraint,
            nameLabel.leadingAnchor.constraint(equalTo: cardLayerView.leadingAnchor, constant: 6),
            nameLabel.trailingAnchor.constraint(equalTo: cardLayerView.trailingAnchor, constant: -6),
            nameLabel.topAnchor.constraint(equalTo: thumbContainer.bottomAnchor, constant: 5),
            nameLabel.bottomAnchor.constraint(lessThanOrEqualTo: cardLayerView.bottomAnchor, constant: -5),
            changeDot.leadingAnchor.constraint(equalTo: cardLayerView.leadingAnchor, constant: 8),
            changeDot.topAnchor.constraint(equalTo: cardLayerView.topAnchor, constant: 8),
            changeDot.widthAnchor.constraint(equalToConstant: 5),
            changeDot.heightAnchor.constraint(equalToConstant: 5),
            lockBadge.leadingAnchor.constraint(equalTo: cardLayerView.leadingAnchor, constant: 7),
            lockBadge.topAnchor.constraint(equalTo: thumbContainer.bottomAnchor, constant: -14),
            bookmarkBadge.leadingAnchor.constraint(equalTo: cardLayerView.leadingAnchor, constant: 7),
            bookmarkBadge.topAnchor.constraint(equalTo: thumbContainer.bottomAnchor, constant: -14),
            bookmarkBadge.heightAnchor.constraint(equalToConstant: 12),
            cloudBadge.trailingAnchor.constraint(equalTo: cardLayerView.trailingAnchor, constant: -7),
            cloudBadge.topAnchor.constraint(equalTo: cardLayerView.topAnchor, constant: 6),
            versionButton.trailingAnchor.constraint(equalTo: cardLayerView.trailingAnchor, constant: -6),
            versionButton.topAnchor.constraint(equalTo: thumbContainer.bottomAnchor, constant: -15),
            versionButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 20),
            versionButton.heightAnchor.constraint(equalToConstant: 15),
            diffLabel.leadingAnchor.constraint(equalTo: cardLayerView.leadingAnchor, constant: 7),
            diffLabel.topAnchor.constraint(equalTo: changeDot.bottomAnchor, constant: 2),
        ])
        view = root
        updateSelectionAppearance()
    }

    override var isSelected: Bool {
        didSet { updateSelectionAppearance() }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancelPendingThumbnail()
        currentEntry = nil; thumbView.image = nil; isShowingRealThumbnail = false; applyThumbnailBorder()
        changeDot.isHidden = true; lockBadge.isHidden = true; _ = bookmarkBadge.configure(state: nil); cloudBadge.isHidden = true
        versionButton.isHidden = true; onToggleVersionStack = nil; diffLabel.isHidden = true
    }

    @objc private func versionClicked() { onToggleVersionStack?() }

    /// Changes only the badges, so a thumbnail request in flight for the same file keeps running.
    func updateBadges(_ badges: GridItemBadges) {
        changeDot.isHidden = !badges.isRecentlyChanged
        changeDot.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.cobalt, for: view.effectiveAppearance)
        lockBadge.isHidden = !badges.isOfficeLocked
        _ = bookmarkBadge.configure(state: badges.isOfficeLocked ? nil : badges.bookmarkState)

        if badges.foldedVersionCount > 0 {
            versionButton.title = "+\(badges.foldedVersionCount)"
            versionButton.toolTip = "\(badges.foldedVersionCount) older \(badges.foldedVersionCount == 1 ? "version" : "versions") hidden — click to expand"
            versionButton.isHidden = false
        } else if badges.isVersionStackExpanded {
            versionButton.title = "▾"
            versionButton.toolTip = "Collapse older versions"
            versionButton.isHidden = false
        } else {
            versionButton.title = ""; versionButton.toolTip = nil; versionButton.isHidden = true
        }

        if let diffBadge = badges.diffBadge {
            diffLabel.stringValue = diffBadge.symbol
            diffLabel.textColor = diffColor(for: diffBadge)
            diffLabel.toolTip = diffBadge.tooltip
            diffLabel.isHidden = false
        } else {
            diffLabel.isHidden = true
        }
    }

    func configure(entry: FileEntry, badges: GridItemBadges) {
        cancelPendingThumbnail()
        currentEntry = entry
        nameLabel.stringValue = entry.name
        let isLockFile = SidecarAndLockFilter.isOfficeLockFile(name: entry.name)
        let alpha: CGFloat = isLockFile ? 0.52 : 1.0
        nameLabel.alphaValue = alpha
        thumbView.alphaValue = alpha
        view.toolTip = entry.name
        updateBadges(badges)
        tagDots.configure(tags: entry.tags)
        switch entry.cloudStatus {
        case .cloudOnly: cloudBadge.image = NSImage(systemSymbolName: "icloud.and.arrow.down", accessibilityDescription: "Cloud only"); cloudBadge.isHidden = false
        case .downloading: cloudBadge.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: "Downloading"); cloudBadge.isHidden = false
        case .downloaded, .local: cloudBadge.isHidden = true
        }
        tagTrailingConstraint.constant = cloudBadge.isHidden ? -5 : -25

        let cacheKey = GridThumbnailKey.make(path: entry.path, modifiedAt: entry.modifiedAt, size: entry.size)
        if let cached = GridThumbnailCache.cache.object(forKey: cacheKey as NSString) {
            showRealThumbnail(cached); return
        }

        thumbView.image = IconCache.shared.icon(for: entry, size: 64)
        thumbWidthConstraint.constant = 64; thumbHeightConstraint.constant = 64
        isShowingRealThumbnail = false; applyThumbnailBorder()

        guard !entry.isDirectory, entry.cloudStatus != .cloudOnly else { return }
        loadGeneration += 1
        let gen = loadGeneration, targetPath = entry.path
        let request = QLThumbnailGenerator.Request(fileAt: entry.url, size: Self.maxThumbBox, scale: 2, representationTypes: [.thumbnail])
        pendingRequest = request
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            guard let cgImage = rep?.cgImage else { return }
            let size = NSSize(width: cgImage.width / 2, height: cgImage.height / 2)
            Task { @MainActor [weak self] in
                guard let self, self.loadGeneration == gen, self.currentEntry?.path == targetPath else { return }
                let img = NSImage(cgImage: cgImage, size: size)
                GridThumbnailCache.cache.setObject(img, forKey: cacheKey as NSString, cost: IconCache.estimatedBitmapCost(img))
                self.showRealThumbnail(img)
                self.pendingRequest = nil
            }
        }
    }

    private func showRealThumbnail(_ image: NSImage) {
        let fit = GridThumbnailKey.aspectFitSize(imageSize: image.size, maxBox: Self.maxThumbBox)
        thumbWidthConstraint.constant = fit.width; thumbHeightConstraint.constant = fit.height
        thumbView.image = image; isShowingRealThumbnail = true; applyThumbnailBorder()
    }

    private func applyThumbnailBorder() {
        if isShowingRealThumbnail {
            thumbView.layer?.cornerRadius = 6
            thumbView.layer?.masksToBounds = true
            thumbView.layer?.borderWidth = 0.5
            thumbView.layer?.borderColor = FmgrTheme.cgColor(NSColor.labelColor.withAlphaComponent(0.10), for: view.effectiveAppearance)
        } else {
            thumbView.layer?.cornerRadius = 0
            thumbView.layer?.masksToBounds = false
            thumbView.layer?.borderWidth = 0
            thumbView.layer?.borderColor = nil
        }
    }

    private func cancelPendingThumbnail() {
        if let pendingRequest {
            QLThumbnailGenerator.shared.cancel(pendingRequest)
            self.pendingRequest = nil
        }
    }

    private func updateSelectionAppearance() {
        let appearance = view.effectiveAppearance
        if isSelected {
            cardLayerView.layer?.backgroundColor = FmgrTheme.cgColor(FmgrTheme.tabActiveFill, for: appearance)
            FmgrTheme.applyHairlineBorder(
                cardLayerView.layer, cornerRadius: 8,
                color: FmgrTheme.cobalt.withAlphaComponent(0.55), borderWidth: 0.5, appearance: appearance
            )
        } else {
            cardLayerView.layer?.backgroundColor = NSColor.clear.cgColor
            cardLayerView.layer?.borderWidth = 0
            cardLayerView.layer?.cornerRadius = 8
        }
    }

    private func diffColor(for badge: DiffBadge) -> NSColor {
        switch badge {
        case .identical: return .tertiaryLabelColor
        case .newerHere: return .systemGreen
        case .olderHere: return .systemOrange
        case .different: return .systemRed
        case .onlyHere: return FmgrTheme.accentText
        }
    }
}

@MainActor
private final class GridItemRootView: NSView {
    var onDoubleClick: (() -> Void)?
    var onAppearanceChange: (() -> Void)?

    override func mouseDown(with event: NSEvent) { super.mouseDown(with: event); if event.clickCount == 2 { onDoubleClick?() } }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); onAppearanceChange?() }
}
