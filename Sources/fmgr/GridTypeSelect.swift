import AppKit
import FmgrCore

extension NSEvent {
    /// Printable text typed without Command, Control, or Option; `nil` for Space (Quick Look) and function keys.
    var typeSelectText: String? {
        guard type == .keyDown,
              modifierFlags.isDisjoint(with: [.command, .control, .option]),
              let characters, !characters.isEmpty, characters != " " else { return nil }
        let isPrintable = characters.unicodeScalars.allSatisfy { scalar in
            // AppKit reports arrows, F-keys, and similar as private-use scalars in this range.
            !CharacterSet.controlCharacters.contains(scalar) && !(0xF700...0xF8FF).contains(scalar.value)
        }
        return isPrintable ? characters : nil
    }
}

extension GridViewController {
    /// Type-select v1 handles directly typed characters only. Hangul and other IME composition would need
    /// `NSTextInputClient`, which is out of scope, so composed syllables do not match here.
    func handleTypeSelect(_ event: NSEvent) -> Bool {
        guard let text = event.typeSelectText else { return false }
        let query = typeSelectBuffer.append(text, now: event.timestamp)
        let currentPath = selectedEntries().first?.path
        let match = TypeSelectMatcher.matchIndex(
            names: entries.map(\.name),
            query: query,
            currentIndex: entries.firstIndex { $0.path == currentPath }
        )
        if let match { selectItem(at: match) }
        return true
    }
}
