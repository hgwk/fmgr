import AppKit
import FmgrCore
import ImageIO
import os
import PDFKit
@preconcurrency import QuickLookThumbnailing
import UniformTypeIdentifiers

@MainActor
final class InspectorViewController: NSViewController {
    private let inspectorView = InspectorView()
    private var currentURLs: [URL] = []
    private var currentShowHidden = false
    private var lastMetadata: FileMetadata?
    private var lastDimensions: (width: Int, height: Int)?
    private var loadGeneration = 0
    private var richLoadGeneration = 0
    private var activeRichLoadTask: Task<Void, Never>?
    private var folderSizeGeneration = 0
    private var activeFolderSizeCancellation: OSAllocatedUnfairLock<Bool>?
    private var gitStatusGeneration = 0
    private var activeGitStatusTask: Task<Void, Never>?
    private var activeThumbnailRequest: QLThumbnailGenerator.Request?

    /// Longer than a typical key-repeat interval, so holding an arrow key never starts reading the files it passes.
    private nonisolated static let richLoadDelay = Duration.milliseconds(130)

    var onQuickLook: (([URL]) -> Void)?
    var onReveal: (([URL]) -> Void)?
    var onOpenInTerminal: (([URL]) -> Void)?
    var onCopyPath: (([URL]) -> Void)?

    override func loadView() {
        inspectorView.onQuickLook = { [weak self] in
            guard let self, !self.currentURLs.isEmpty else { return }
            self.onQuickLook?(self.currentURLs)
        }
        inspectorView.onReveal = { [weak self] in
            guard let self, !self.currentURLs.isEmpty else { return }
            self.onReveal?(self.currentURLs)
        }
        inspectorView.onOpenInTerminal = { [weak self] in
            guard let self, !self.currentURLs.isEmpty else { return }
            self.onOpenInTerminal?(self.currentURLs)
        }
        inspectorView.onCopyPath = { [weak self] in
            guard let self, !self.currentURLs.isEmpty else { return }
            self.onCopyPath?(self.currentURLs)
        }
        inspectorView.onCalculateFolderSize = { [weak self] in
            self?.calculateFolderSize()
        }
        inspectorView.onCheckGitStatus = { [weak self] in
            self?.checkGitStatus()
        }
        view = inspectorView
    }

    func show(urls: [URL], showHidden: Bool, force: Bool = false) {
        let normalized = urls.map { URL(fileURLWithPath: DirectoryHistory.normalize($0.path)) }
        if !force && normalized.map(\.path) == currentURLs.map(\.path) {
            loadTags()
            if currentShowHidden != showHidden {
                currentShowHidden = showHidden
                if let lastMetadata {
                    inspectorView.render(metadata: lastMetadata, imagePixelSize: lastDimensions, showHidden: showHidden)
                }
            }
            return
        }
        cancelPendingRichLoad()
        cancelPendingThumbnail()
        cancelPendingFolderSize()
        cancelPendingGitStatus()
        currentURLs = normalized
        currentShowHidden = showHidden
        lastMetadata = nil
        lastDimensions = nil
        loadGeneration += 1
        let generation = loadGeneration
        let richGen = richLoadGeneration
        inspectorView.updateRichInfo(nil, pdfPageCount: nil)
        inspectorView.updateFolderSize(.idle)
        inspectorView.tagsRow.show([])
        loadTags()

        guard !normalized.isEmpty else {
            inspectorView.showEmptyState()
            return
        }

        if normalized.count >= 2 {
            let quick = SelectionSummary(totalCount: normalized.count, fileCount: 0, folderCount: 0, totalFileBytes: 0, parentDirectoryPath: nil)
            inspectorView.showMultiSelection(summary: quick)
            Task.detached(priority: .userInitiated) {
                let summary = SelectionSummary.load(urls: normalized)
                await MainActor.run { [weak self] in
                    guard let self, self.loadGeneration == generation else { return }
                    self.inspectorView.showMultiSelection(summary: summary)
                }
            }
            return
        }

        let targetURL = normalized[0]
        let placeholder = IconCache.shared.icon(forPath: targetURL.path, size: 96)
        inspectorView.showPlaceholder(
            name: DirectoryHistory.displayTitle(for: targetURL.path),
            path: targetURL.path,
            icon: placeholder
        )

        Task.detached(priority: .userInitiated) {
            let metadata = FileMetadata.load(for: targetURL)
            let canReadContents = !metadata.isTraversableDirectory && !Self.isCloudPlaceholder(at: targetURL)
            let dimensions = canReadContents ? Self.readImagePixelSize(at: targetURL) : nil
            await MainActor.run { [weak self] in
                guard let self, self.loadGeneration == generation else { return }
                self.lastMetadata = metadata
                self.lastDimensions = dimensions
                self.inspectorView.render(
                    metadata: metadata,
                    imagePixelSize: dimensions,
                    showHidden: self.currentShowHidden
                )
                if canReadContents {
                    self.requestThumbnail(for: targetURL, generation: generation)
                }
                self.loadRichMetadata(for: targetURL, isDirectory: metadata.isTraversableDirectory, generation: richGen)
            }
        }
    }

    /// Also runs when the same item is shown again, because a reload follows every tag change.
    private func loadTags() {
        guard currentURLs.count == 1, let path = currentURLs.first?.path else { return }
        let generation = loadGeneration
        Task.detached(priority: .userInitiated) {
            let tags = FinderTags.read(path: path)
            await MainActor.run { [weak self] in
                guard let self, self.loadGeneration == generation else { return }
                self.inspectorView.tagsRow.show(tags)
            }
        }
    }

    /// Shows the Git branch right away, then waits before reading file contents, which can hash up to 64 MB.
    private func loadRichMetadata(for url: URL, isDirectory: Bool, generation: Int) {
        activeRichLoadTask = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return }
            let branch = GitRepoInspector.readBranchOnly(for: url)
            await MainActor.run { [weak self] in
                guard let self, self.richLoadGeneration == generation else { return }
                self.inspectorView.updateGitStatus(branch.map(GitStatusDisplayState.branch) ?? .hidden)
            }
            // The branch is all that a folder has to show.
            guard !isDirectory else { return }

            try? await Task.sleep(for: Self.richLoadDelay)
            guard !Task.isCancelled else { return }
            let rich = FileRichMetadata.load(for: url, isDirectory: false, isCancelled: { Task.isCancelled })
            guard !Task.isCancelled else { return }
            let pdfPages: Int?
            if url.pathExtension.lowercased() == "pdf", !CloudItemStatus.isDataless(path: url.path) {
                pdfPages = PDFDocument(url: url)?.pageCount
            } else {
                pdfPages = nil
            }
            await MainActor.run { [weak self] in
                guard let self, self.richLoadGeneration == generation else { return }
                // `updateRichInfo` resets the Git row, which may already show a status check the user started.
                let gitStatus = self.inspectorView.gitStatusState
                self.inspectorView.updateRichInfo(rich, pdfPageCount: pdfPages)
                self.inspectorView.updateGitStatus(gitStatus)
            }
        }
    }

    private func cancelPendingRichLoad() {
        activeRichLoadTask?.cancel()
        activeRichLoadTask = nil
        richLoadGeneration += 1
    }

    private func requestThumbnail(for url: URL, generation: Int) {
        let scale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 480, height: 560),
            scale: scale,
            representationTypes: .thumbnail
        )
        activeThumbnailRequest = request
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            let image = representation?.nsImage
            Task { @MainActor [weak self] in
                guard let self, self.loadGeneration == generation else { return }
                self.activeThumbnailRequest = nil
                if let image {
                    self.inspectorView.setPreviewImage(image, isThumbnail: true)
                }
            }
        }
    }

    private func calculateFolderSize() {
        guard currentURLs.count == 1,
              let metadata = lastMetadata,
              metadata.isTraversableDirectory else { return }
        cancelPendingFolderSize()
        folderSizeGeneration += 1
        let generation = folderSizeGeneration
        let flag = OSAllocatedUnfairLock(initialState: false)
        activeFolderSizeCancellation = flag
        let targetURL = currentURLs[0]
        inspectorView.updateFolderSize(.calculating)

        Task.detached(priority: .utility) {
            let result = FolderSizeCalculator.calculate(
                url: targetURL,
                isCancelled: { flag.withLock { $0 } }
            )
            await MainActor.run { [weak self] in
                guard let self, self.folderSizeGeneration == generation, !flag.withLock({ $0 }) else { return }
                self.activeFolderSizeCancellation = nil
                self.inspectorView.updateFolderSize(result.map(FolderSizeDisplayState.loaded) ?? .unavailable)
            }
        }
    }

    private func cancelPendingFolderSize() {
        activeFolderSizeCancellation?.withLock { $0 = true }
        activeFolderSizeCancellation = nil
        folderSizeGeneration += 1
    }

    /// Runs `git status` only on an explicit click; selection alone just reads the branch name.
    private func checkGitStatus() {
        guard currentURLs.count == 1 else { return }
        let branch: String
        switch inspectorView.gitStatusState {
        case let .branch(name), let .unavailable(name): branch = name
        case .hidden, .checking, .loaded: return
        }
        cancelPendingGitStatus()
        let generation = gitStatusGeneration
        let targetURL = currentURLs[0]
        inspectorView.updateGitStatus(.checking(branch))

        activeGitStatusTask = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return }
            let summary = GitRepoInspector.loadStatus(for: targetURL)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.gitStatusGeneration == generation else { return }
                self.activeGitStatusTask = nil
                self.inspectorView.updateGitStatus(summary.map(GitStatusDisplayState.loaded) ?? .unavailable(branch))
            }
        }
    }

    private func cancelPendingGitStatus() {
        activeGitStatusTask?.cancel()
        activeGitStatusTask = nil
        gitStatusGeneration += 1
    }

    private func cancelPendingThumbnail() {
        if let activeThumbnailRequest {
            QLThumbnailGenerator.shared.cancel(activeThumbnailRequest)
            self.activeThumbnailRequest = nil
        }
    }

    /// True when reading the file would make the cloud provider download it.
    private nonisolated static func isCloudPlaceholder(at url: URL) -> Bool {
        let resolved = url.resolvingSymlinksInPath()
        if CloudItemStatus.isDataless(path: resolved.path) { return true }
        let values = try? resolved.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        return values?.ubiquitousItemDownloadingStatus == .notDownloaded
    }

    private nonisolated static func readImagePixelSize(at url: URL) -> (width: Int, height: Int)? {
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else {
            return nil
        }
        return (width, height)
    }
}
