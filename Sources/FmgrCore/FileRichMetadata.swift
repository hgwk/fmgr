import CryptoKit
import Foundation

public struct FileRichMetadata: Equatable, Sendable {
    public let sha256Prefix: String?
    public let textLineCount: Int?
    public let markdownHeading: String?
    public let textSnippet: String?
    public let isOfficeLocked: Bool
    public let gitSummary: String?
    public let pptxSlideCount: Int?
    public let pptxFirstTitle: String?
    public let xlsxSheetNames: [String]?
    public let zipSummary: ZipArchiveSummary?

    public init(
        sha256Prefix: String? = nil,
        textLineCount: Int? = nil,
        markdownHeading: String? = nil,
        textSnippet: String? = nil,
        isOfficeLocked: Bool = false,
        gitSummary: String? = nil,
        pptxSlideCount: Int? = nil,
        pptxFirstTitle: String? = nil,
        xlsxSheetNames: [String]? = nil,
        zipSummary: ZipArchiveSummary? = nil
    ) {
        self.sha256Prefix = sha256Prefix
        self.textLineCount = textLineCount
        self.markdownHeading = markdownHeading
        self.textSnippet = textSnippet
        self.isOfficeLocked = isOfficeLocked
        self.gitSummary = gitSummary
        self.pptxSlideCount = pptxSlideCount
        self.pptxFirstTitle = pptxFirstTitle
        self.xlsxSheetNames = xlsxSheetNames
        self.zipSummary = zipSummary
    }

    public var hasAnyValue: Bool {
        sha256Prefix != nil
            || textLineCount != nil
            || markdownHeading != nil
            || textSnippet != nil
            || isOfficeLocked
            || gitSummary != nil
            || pptxSlideCount != nil
            || pptxFirstTitle != nil
            || (xlsxSheetNames?.isEmpty == false)
            || zipSummary != nil
    }

    private static let maxHashBytes: Int64 = 64 * 1024 * 1024
    private static let maxTextInspectBytes: Int64 = 2 * 1024 * 1024
    private static let hashChunkSize = 64 * 1024
    private static let maxSnippetLines = 12
    private static let maxSnippetChars = 1_500

    private static let textExtensions: Set<String> = [
        "md", "markdown", "txt", "json", "swift", "py", "js", "ts", "tsx", "jsx",
        "css", "html", "xml", "yaml", "yml", "toml", "sh", "zsh", "csv", "tsv",
        "log", "ini", "cfg",
    ]
    private static let officeExtensions: Set<String> = ["docx", "xlsx", "pptx"]
    private static let markdownExtensions: Set<String> = ["md", "markdown"]

    public static func load(for url: URL, isDirectory: Bool = false) -> FileRichMetadata {
        let resolved = url.resolvingSymlinksInPath()
        let gitSummary = loadGitSummary(for: resolved)
        if isDirectory {
            return FileRichMetadata(gitSummary: gitSummary)
        }

        let locked = isOfficeLocked(for: resolved)
        let dataless = CloudItemStatus.isDataless(path: resolved.path)
        let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .ubiquitousItemDownloadingStatusKey])
        let cloudNotDownloaded = values?.ubiquitousItemDownloadingStatus == .notDownloaded
        guard !dataless, !cloudNotDownloaded, values?.isRegularFile == true else {
            return FileRichMetadata(isOfficeLocked: locked, gitSummary: gitSummary)
        }

        let fileSize = Int64(values?.fileSize ?? 0)
        let hashPrefix = fileSize <= maxHashBytes ? computeSHA256Prefix(for: resolved) : nil

        let ext = resolved.pathExtension.lowercased()
        var lineCount: Int?
        var heading: String?
        var snippet: String?
        if textExtensions.contains(ext), fileSize <= maxTextInspectBytes {
            if let textInfo = readTextPreview(for: resolved, isMarkdown: markdownExtensions.contains(ext)) {
                lineCount = textInfo.lineCount
                heading = textInfo.heading
                snippet = textInfo.snippet
            }
        }

        var pptxSlideCount: Int?
        var pptxFirstTitle: String?
        var xlsxSheetNames: [String]?
        var zipSummary: ZipArchiveSummary?
        if fileSize <= maxHashBytes {
            if ext == "xlsx" {
                xlsxSheetNames = OfficeXMLSummary.loadXLSXSheets(for: resolved)
            } else if ext == "pptx" {
                let pptx = OfficeXMLSummary.loadPPTXSummary(for: resolved)
                pptxSlideCount = pptx.slideCount
                pptxFirstTitle = pptx.firstTitle
            }
        }
        if ext == "zip" {
            zipSummary = ZipArchiveSummary.load(for: resolved)
        }

        return FileRichMetadata(
            sha256Prefix: hashPrefix,
            textLineCount: lineCount,
            markdownHeading: heading,
            textSnippet: snippet,
            isOfficeLocked: locked,
            gitSummary: gitSummary,
            pptxSlideCount: pptxSlideCount,
            pptxFirstTitle: pptxFirstTitle,
            xlsxSheetNames: xlsxSheetNames,
            zipSummary: zipSummary
        )
    }

    public static func isOfficeLocked(for url: URL, fileManager: FileManager = .default) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard officeExtensions.contains(ext) else { return false }
        let parent = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        if fileManager.fileExists(atPath: parent.appendingPathComponent("~$" + name).path) {
            return true
        }
        if name.count > 2 {
            let shortened = "~$" + String(name.dropFirst(2))
            if fileManager.fileExists(atPath: parent.appendingPathComponent(shortened).path) {
                return true
            }
        }
        return false
    }

    public static func findGitRoot(for url: URL, fileManager: FileManager = .default) -> URL? {
        var isDir: ObjCBool = false
        let exists = fileManager.fileExists(atPath: url.path, isDirectory: &isDir)
        var cursor = (exists && isDir.boolValue ? url : url.deletingLastPathComponent()).standardizedFileURL
        while true {
            if fileManager.fileExists(atPath: cursor.appendingPathComponent(".git").path) {
                return cursor
            }
            if cursor.path == "/" || cursor.path.isEmpty { return nil }
            let parent = cursor.deletingLastPathComponent().standardizedFileURL
            if parent.path == cursor.path { return nil }
            cursor = parent
        }
    }

    public static func parseGitStatusPorcelain(_ output: String) -> String? {
        let lines = output.split(whereSeparator: \.isNewline)
        guard let first = lines.first, first.hasPrefix("## ") else { return nil }
        let header = String(first.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        let branch: String
        if header.hasPrefix("HEAD (no branch)") {
            branch = "detached"
        } else if header.hasPrefix("No commits yet on ") {
            branch = String(header.dropFirst("No commits yet on ".count)).components(separatedBy: "...").first ?? "main"
        } else {
            let beforeDots = header.components(separatedBy: "...").first ?? header
            branch = beforeDots.components(separatedBy: " ").first ?? beforeDots
        }
        let changed = lines.dropFirst().filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        return changed == 0 ? "\(branch) · clean" : "\(branch) · \(changed) changed"
    }

    public static func loadGitSummary(for url: URL, timeoutSeconds: TimeInterval = 1.5) -> String? {
        guard let root = findGitRoot(for: url) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        // Runs on mere selection, so commands named by the repo's own config must not execute.
        process.arguments = [
            "--no-optional-locks",
            "-c", "core.fsmonitor=false",
            "-c", "core.untrackedCache=false",
            "-c", "core.hooksPath=/dev/null",
            "-C", root.path,
            "status", "--porcelain=v1", "-b", "--untracked-files=normal",
        ]
        var env = ProcessInfo.processInfo.environment
        env["GIT_OPTIONAL_LOCKS"] = "0"
        process.environment = env

        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = Pipe()

        final class OutputBuffer: @unchecked Sendable {
            private let lock = NSLock()
            private var data = Data()
            func append(_ chunk: Data) { lock.lock(); data.append(chunk); lock.unlock() }
            func snapshot() -> Data { lock.lock(); defer { lock.unlock() }; return data }
        }
        let buffer = OutputBuffer()
        let done = DispatchSemaphore(value: 0)
        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if !chunk.isEmpty { buffer.append(chunk) }
        }
        process.terminationHandler = { _ in done.signal() }

        do { try process.run() } catch {
            outPipe.fileHandleForReading.readabilityHandler = nil
            return nil
        }

        let waitResult = done.wait(timeout: .now() + timeoutSeconds)
        outPipe.fileHandleForReading.readabilityHandler = nil
        if waitResult == .timedOut {
            process.terminate()
            return nil
        }
        let tail = outPipe.fileHandleForReading.readDataToEndOfFile()
        if !tail.isEmpty { buffer.append(tail) }
        guard process.terminationStatus == 0 else { return nil }
        let output = String(decoding: buffer.snapshot(), as: UTF8.self)
        return parseGitStatusPorcelain(output)
    }

    private static func computeSHA256Prefix(for url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            guard let chunk = try? handle.read(upToCount: hashChunkSize), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    private static func readTextPreview(for url: URL, isMarkdown: Bool) -> (lineCount: Int, heading: String?, snippet: String)? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        let allLines = text.split(separator: "\n", omittingEmptySubsequences: false)
        var lineCount = allLines.count
        if text.isEmpty { lineCount = 0 }
        else if text.hasSuffix("\n") { lineCount = max(0, lineCount - 1) }

        var heading: String?
        if isMarkdown {
            for line in allLines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("#") {
                    let afterHashes = trimmed.drop { $0 == "#" }
                    if afterHashes.first == " " {
                        heading = afterHashes.trimmingCharacters(in: .whitespaces)
                        break
                    }
                }
            }
        }

        let headLines = allLines.prefix(maxSnippetLines).map(String.init).joined(separator: "\n")
        let snippet = headLines.count > maxSnippetChars
            ? String(headLines.prefix(maxSnippetChars))
            : headLines
        return (lineCount, heading, snippet)
    }
}
