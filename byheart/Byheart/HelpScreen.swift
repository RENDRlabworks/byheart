import ByheartKit
import SwiftUI

struct HelpScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Steps("Save a quote", [
                    "Select the words you want in Safari, Books or another app.",
                    "Tap Share. In some apps you first tap the arrow at the end of the menu over the text.",
                    "Pick Byheart, check the author and source, and tap Save.",
                ])
                Steps("If Byheart is not in the list", [
                    "Scroll the row of apps to the end and tap More.",
                    "Pick Byheart there. To keep it in the row, tap Edit and add it.",
                ])
            }
            .padding(16)
        }
        .primerScreen()
        .navigationTitle("Save from other apps")
    }
}

/// What to do, in numbered steps, with room for a picture above them.
struct Steps<Picture: View>: View {
    @Environment(\.byheartPalette) private var palette
    let title: String
    let steps: [String]
    let picture: Picture

    init(_ title: String, _ steps: [String], @ViewBuilder picture: () -> Picture) {
        self.title = title
        self.steps = steps
        self.picture = picture()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.geist(16, .semibold)).accessibilityAddTraits(.isHeader)
            picture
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

extension Steps where Picture == EmptyView {
    init(_ title: String, _ steps: [String]) {
        self.init(title, steps) { EmptyView() }
    }
}
