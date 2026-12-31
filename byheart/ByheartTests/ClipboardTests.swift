import ByheartCore
import XCTest

@MainActor
final class ClipboardTests: XCTestCase {
    /// What a stand-in clipboard has been given so far.
    private final class Written: @unchecked Sendable {
        private let lock = NSLock()
        private var texts: [String] = []
        func add(_ text: String) { lock.withLock { texts.append(text) } }
        var all: [String] { lock.withLock { texts } }
    }

    func testAStuckClipboardDoesNotHoldUpTheApp() async throws {
        let written = Written()
        let stuck = DispatchSemaphore(value: 0)
        let clipboard = Clipboard { text in
            _ = stuck.wait(timeout: .now() + 60)
            written.add(text)
        }
        var isCopied = false
        clipboard.copy("Simplify, simplify.") { isCopied = true }
        // The app carries on, and does not say "Copied" before it is true.
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(isCopied)
        XCTAssertEqual(written.all, [])

        stuck.signal()
        for _ in 0..<1000 where !isCopied { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(isCopied)
        XCTAssertEqual(written.all, ["Simplify, simplify."])
    }

    func testTheLastCopyIsTheOneThatStays() async throws {
        let written = Written()
        let clipboard = Clipboard { text in
            if text == "0" { Thread.sleep(forTimeInterval: 0.1) }
            written.add(text)
        }
        var copies = 0
        for number in 0..<20 { clipboard.copy("\(number)") { copies += 1 } }
        for _ in 0..<1000 where copies < 20 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(copies, 20)
        XCTAssertEqual(written.all, (0..<20).map(String.init))
    }
}
