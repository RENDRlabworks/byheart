import Foundation

/// Puts together what the speech recogniser reports. It keeps revising its text, and after a pause it
/// may either carry on or start again with only the new words. Both have to end up as one text.
public struct Transcript: Sendable {
    private var settled = ""
    private var current = ""
    private var isPaused = false

    public init() {}

    public var text: String { Self.join(settled, current) }

    /// `endsPhrase` is true when the recogniser says the speaker has paused.
    public mutating func hear(_ text: String, endsPhrase: Bool = false) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The last report can be empty even though words came before it.
        guard !text.isEmpty else { return }
        if startsOver(text) { settled = self.text }
        current = text
        isPaused = endsPhrase
    }

    private func startsOver(_ text: String) -> Bool {
        let old = Self.words(current), new = Self.words(text)
        guard !old.isEmpty else { return false }
        if isPaused {
            let opening = zip(old, new).prefix(4).map { $0 == $1 }
            let same = opening.filter { $0 }.count * 2 >= opening.count
            return !(same && new.count >= old.count - 2)
        }
        // Without word of a pause, only a sudden loss of most of the text means a new start.
        return old.count >= 4 && new.count * 2 < old.count
    }

    /// Adds dictated words after what is already there, with a space unless there is one.
    public static func join(_ first: String, _ second: String) -> String {
        if first.isEmpty || second.isEmpty { return first + second }
        return first + (first.last!.isWhitespace ? "" : " ") + second
    }

    public static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "\u{2019}" }.map(String.init)
    }
}
