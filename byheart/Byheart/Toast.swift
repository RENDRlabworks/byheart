import ByheartKit
import SwiftUI

/// A short message at the bottom of the library, with what can be done about it when there is something.
struct Toast: Identifiable {
    let id = UUID()
    let message: String
    let action: (title: String, run: () -> Void)?
    let isFailure: Bool

    init(_ message: String, undo: (() -> Void)? = nil) {
        self.message = message
        action = undo.map { ("Undo", $0) }
        isFailure = false
    }

    init(_ problem: Problem) {
        message = problem.message
        action = ("Try again", problem.tryAgain)
        isFailure = true
    }
}

struct ToastBar: View {
    @Environment(\.byheartPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var toast: Toast?

    var body: some View {
        ZStack {
            if let toast {
                HStack(spacing: 16) {
                    Text(toast.message).font(.geist(14)).frame(maxWidth: .infinity, alignment: .leading)
                    if let action = toast.action {
                        Button {
                            // Goes first, because the action can leave a message of its own.
                            self.toast = nil
                            action.run()
                        } label: {
                            Text(action.title).font(.geist(14, .semibold)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .foregroundStyle(palette.canvas)
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .background(palette.text, in: RoundedRectangle(cornerRadius: Primer.radius))
                .padding(16)
                .transition(slide)
                .id(toast.id)
            }
        }
        .animation(.easeOut(duration: 0.2), value: toast?.id)
        .sensoryFeedback(trigger: toast?.id) { _, _ in toast.map { $0.isFailure ? .error : .success } }
        .task(id: toast?.id) {
            guard let toast else { return }
            AccessibilityNotification.Announcement(toast.message).post()
            try? await Task.sleep(for: .message(.seconds(toast.isFailure ? 10 : 5)))
            if !Task.isCancelled { self.toast = nil }
        }
    }

    private var slide: AnyTransition {
        reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom).combined(with: .opacity)
    }
}

extension Duration {
    /// How long a short message stays.
    static func message(_ length: Duration) -> Duration {
        #if DEBUG
        // The test runner can need several seconds just to find it.
        if DemoLibrary.isRequested { return .seconds(30) }
        #endif
        return length
    }
}
