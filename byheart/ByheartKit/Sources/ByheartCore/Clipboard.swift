import Foundation

/// Copies text without holding up the screen. iOS answers only once the clipboard has the text, and that
/// can take seconds, so the waiting happens on a queue. One at a time, so the last thing copied is what gets pasted.
public struct Clipboard: Sendable {
    private let queue = DispatchQueue(label: "clipboard", qos: .userInitiated)
    private let write: @Sendable (String) -> Void

    public init(write: @escaping @Sendable (String) -> Void) {
        self.write = write
    }

    /// Calls `done` once the text is ready to paste.
    public func copy(_ text: String, done: @escaping @MainActor () -> Void) {
        queue.async { [write] in
            write(text)
            Task { @MainActor in done() }
        }
    }
}
