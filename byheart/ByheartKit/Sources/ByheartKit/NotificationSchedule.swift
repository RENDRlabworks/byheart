import Foundation
import Observation
import UserNotifications

/// Where notifications wait for their time. iOS keeps one for the whole app, so every kind of notification shares it.
@MainActor
protocol WaitingNotifications {
    /// The identifiers of everything that waits, whatever put it there.
    func waiting() async -> [String]
    /// Takes the place of one with the same identifier.
    func add(_ request: UNNotificationRequest) async throws
    func remove(_ identifiers: [String]) async
}

/// Keeps one kind of notification up to date, and leaves every other kind alone.
@MainActor
@Observable
final class NotificationSchedule {
    /// Whether iOS turned some of them down the last time.
    private(set) var isIncomplete = false
    /// How the identifiers of this kind start. No other kind may use the same.
    private let prefix: String
    private let queue: any WaitingNotifications
    @ObservationIgnored private var next: [UNNotificationRequest]?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(prefix: String, queue: any WaitingNotifications) {
        self.prefix = prefix
        self.queue = queue
    }

    /// Makes these the only ones of their kind that wait. One change at a time, and a newer one goes first.
    func replace(with requests: [UNNotificationRequest]) {
        next = requests
        guard work == nil else { return }
        work = Task {
            while let wanted = next {
                next = nil
                await put(wanted)
            }
            work = nil
        }
    }

    /// Returns when nothing is left to do.
    func finish() async {
        await work?.value
    }

    private func put(_ wanted: [UNNotificationRequest]) async {
        var refused = 0
        for request in wanted {
            do { try await queue.add(request) } catch { refused += 1 }
            // What replaces this cleans up as well.
            if next != nil { return }
        }
        // Last, so there is never a moment with none at all.
        let wantedIDs = Set(wanted.map(\.identifier))
        let old = await queue.waiting().filter { $0.hasPrefix(prefix) && !wantedIDs.contains($0) }
        if !old.isEmpty { await queue.remove(old) }
        if isIncomplete != (refused > 0) { isIncomplete = refused > 0 }
    }
}

/// The real one. iOS answers on a thread of its own, so the closures it calls must not belong to the main one.
struct SystemNotifications: WaitingNotifications {
    private var center: UNUserNotificationCenter { .current() }

    func waiting() async -> [String] {
        await withCheckedContinuation { continuation in
            center.getPendingNotificationRequests { @Sendable requests in
                continuation.resume(returning: requests.map { $0.identifier })
            }
        }
    }

    func add(_ request: UNNotificationRequest) async throws {
        #if DEBUG
        if DailyQuote.isTurnedDown { throw CocoaError(.featureUnsupported) }
        #endif
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            center.add(request) { @Sendable error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
    }

    /// iOS removes them in its own time, and would take along a new one with the same identifier. So this waits until they are gone.
    func remove(_ identifiers: [String]) async {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        for _ in 0..<20 {
            guard await waiting().contains(where: { identifiers.contains($0) }) else { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}
