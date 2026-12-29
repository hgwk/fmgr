import AppKit
import FmgrCore

@MainActor
enum FileDropHandler {
    struct Proposal {
        let operation: NSDragOperation
        let action: DropAction
        let sources: [URL]
        let destination: URL
    }

    /// Carries the completed count and first error to callers that show `localizedDescription`.
    private struct DropTransferError: LocalizedError {
        let errorDescription: String?
    }

    static func readFileURLs(from info: any NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL]) ?? []
    }

    static func validate(info: any NSDraggingInfo, destinationURL: URL) -> Proposal? {
        guard LocalFileSystemEngine().directoryExists(at: destinationURL) else { return nil }
        let raw = readFileURLs(from: info)
        guard !raw.isEmpty else { return nil }

        let allowsMove = info.draggingSourceOperationMask.contains(.move)
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        let action = FileDropValidator.resolveAction(
            sourceAllowsMove: allowsMove,
            optionKeyHeld: optionHeld,
            sources: raw,
            destination: destinationURL
        )
        let valid = FileDropValidator.validSources(from: raw, into: destinationURL, action: action)
        guard !valid.isEmpty else { return nil }
        let op: NSDragOperation = action == .copy ? .copy : .move
        return Proposal(operation: op, action: action, sources: valid, destination: destinationURL)
    }

    static func performDrop(
        sources: [URL],
        destinationURL: URL,
        action: DropAction,
        onRecordUndo: (@MainActor (FileUndoAction) -> Void)? = nil,
        onStart: (@MainActor (String) -> Void)? = nil,
        onComplete: @escaping @MainActor (Result<[URL], Error>) -> Void
    ) {
        FileTransferCenter.shared.start(
            action == .move ? .move(to: destinationURL) : .copy(to: destinationURL),
            sources: sources,
            onRecordUndo: { undoAction in onRecordUndo?(undoAction) },
            onProgress: { message in onStart?(message) },
            onFinish: { result in
                if let failureText = result.failureText {
                    onComplete(.failure(DropTransferError(errorDescription: failureText)))
                    return
                }
                onComplete(.success(result.outcome.urls))
                guard result.outcome.wasCancelled else { return }
                // Callers report a plain count and then reload, so replace that text once the reload settles.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    MainActor.assumeIsolated { onStart?(result.statusText) }
                }
            }
        )
    }

    static func completionMessage(action: DropAction, count: Int) -> String {
        let verb = action == .move ? "Moved" : "Copied"
        let noun = count == 1 ? "item" : "items"
        return "\(verb) \(count) \(noun)"
    }
}
