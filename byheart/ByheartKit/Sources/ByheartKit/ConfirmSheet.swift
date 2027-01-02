import SwiftUI

/// A short "are you sure" sheet. Used in place of the system alert, which cannot show Geist.
public struct ConfirmSheet: View {
    @Environment(\.byheartPalette) private var palette
    private let title: String
    private let message: String
    private let action: String
    private let refusal: String
    private let onConfirm: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 220

    public init(title: String, message: String, action: String, refusal: String = "Cancel", onConfirm: @escaping () -> Void) {
        self.title = title
        self.message = message
        self.action = action
        self.refusal = refusal
        self.onConfirm = onConfirm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.geist(17, .semibold))
                Text(message).font(.geist(15)).foregroundStyle(palette.textMuted)
            }
            VStack(spacing: 8) {
                Button(action) {
                    dismiss()
                    onConfirm()
                }
                .buttonStyle(PrimerButtonStyle(.dangerPrimary, fillsWidth: true))
                .accessibilityIdentifier("confirm")
                Button(refusal) { dismiss() }.buttonStyle(PrimerButtonStyle(fillsWidth: true))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, 8)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .foregroundStyle(palette.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(height)])
        .presentationBackground(palette.canvas)
    }
}
