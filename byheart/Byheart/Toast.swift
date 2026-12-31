import ByheartKit
import SwiftUI

/// A short message at the bottom of the library, with a way back when there is one.
struct Toast: Identifiable {
    let id = UUID()
    let message: String
    let undo: (() -> Void)?

    init(_ message: String, undo: (() -> Void)? = nil) {
        self.message = message
        self.undo = undo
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
                    if let undo = toast.undo {
                        Button {
                            undo()
                            self.toast = nil
                        } label: {
                            Text("Undo").font(.geist(14, .semibold)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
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
        .sensoryFeedback(.success, trigger: toast?.id) { _, new in new != nil }
        .task(id: toast?.id) {
            guard let toast else { return }
            AccessibilityNotification.Announcement(toast.message).post()
            try? await Task.sleep(for: .message(.seconds(5)))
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
