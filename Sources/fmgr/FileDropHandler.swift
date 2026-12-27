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
        let verb = action == .move ? "Moving" : "Copying"
        let noun = sources.count == 1 ? "item" : "items"
        onStart?("\(verb) \(sources.count) \(noun)…")

        Task.detached(priority: .userInitiated) {
            do {
                let result: [URL]
                let moveRecords: [FileMoveRecord]
                if action == .move {
                    let moved = try FileOperations.moveItemsWithRecords(sources, toDirectory: destinationURL)
                    result = moved.urls; moveRecords = moved.records
                } else {
                    result = try FileOperations.copyItems(sources, toDirectory: destinationURL)
                    moveRecords = []
                }
                await MainActor.run {
                    if !moveRecords.isEmpty { onRecordUndo?(.move(items: moveRecords)) }
                    else if action == .copy && !result.isEmpty { onRecordUndo?(.create(kind: .copy, items: result)) }
                    onComplete(.success(result))
                }
            } catch {
                await MainActor.run { onComplete(.failure(error)) }
            }
        }
    }

    static func completionMessage(action: DropAction, count: Int) -> String {
        let verb = action == .move ? "Moved" : "Copied"
        let noun = count == 1 ? "item" : "items"
        return "\(verb) \(count) \(noun)"
    }
}
