import ByheartKit
import SwiftUI

struct HelpScreen: View {
    @Environment(\.byheartPalette) private var palette

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                steps("Save a quote", [
                    "Select the words you want in Safari, Books or another app.",
                    "Tap Share. In some apps you first tap the arrow at the end of the menu over the text.",
                    "Pick Byheart, check the author and source, and tap Save.",
                ])
                steps("If Byheart is not in the list", [
                    "Scroll the row of apps to the end and tap More.",
                    "Pick Byheart there. To keep it in the row, tap Edit and add it.",
                ])
            }
            .padding(16)
        }
        .primerScreen()
        .navigationTitle("Save from other apps")
    }

    private func steps(_ title: String, _ steps: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.geist(16, .semibold)).accessibilityAddTraits(.isHeader)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1).").font(.geist(15, .medium)).monospacedDigit().foregroundStyle(palette.textMuted)
                    Text(step).font(.geist(15)).lineSpacing(3)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
