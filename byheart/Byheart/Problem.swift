import ByheartKit
import SwiftUI

/// A change that could not be made, and a way to ask for exactly the same change again.
struct Problem: Identifiable {
    let id = UUID()
    let message: String
    let reason: String
    let tryAgain: () -> Void

    /// Makes the change, then reports the problem, or nil when it worked.
    /// The change runs again as it is, so it has to say what the result should be and not "the other way around".
    @MainActor
    static func attempt(_ message: String, report: @escaping (Problem?) -> Void, change: @escaping () throws -> Void) {
        do {
            try change()
            report(nil)
        } catch {
            report(Problem(message: message, reason: error.localizedDescription) {
                attempt(message, report: report, change: change)
            })
        }
    }
}

extension View {
    /// Keeps the problem in sight at the bottom, however long the page is.
    func showing(_ problem: Problem?) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if let problem { ProblemBar(problem: problem) }
        }
    }
}

private struct ProblemBar: View {
    @Environment(\.byheartPalette) private var palette
    let problem: Problem

    var body: some View {
        Notice(.danger, symbol: "exclamationmark.octagon") {
            Text(text)
            Button("Try again", action: problem.tryAgain).buttonStyle(PrimerButtonStyle())
        }
        .foregroundStyle(palette.text)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(palette.canvas)
        .overlay(alignment: .top) { Hairline() }
        .task(id: problem.id) { AccessibilityNotification.Announcement(text).post() }
    }

    private var text: String { "\(problem.message) \(problem.reason)" }
}
