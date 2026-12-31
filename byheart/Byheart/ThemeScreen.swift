import ByheartCore
import ByheartKit
import SwiftUI

struct ThemeScreen: View {
    @Binding var selection: ByheartTheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.byheartPalette) private var palette

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Button { selection = .system } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "circle.lefthalf.filled").font(.title2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("System").font(.geist(16, .semibold))
                            Text("Follows your iPhone").font(.geist(14)).foregroundStyle(palette.textMuted)
                        }
                        Spacer(minLength: 0)
                        if selection == .system {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.tint)
                        }
                    }
                    .padding(14)
                    .primerBox()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("System")
                .accessibilityHint("Follows your iPhone’s appearance")
                .accessibilityAddTraits(selection == .system ? .isSelected : [])
                .accessibilityIdentifier("theme-system")

                let column = GridItem(.flexible(), spacing: 12)
                LazyVGrid(columns: typeSize.isAccessibilitySize ? [column] : [column, column], spacing: 12) {
                    ForEach(ByheartTheme.allCases.filter { $0 != .system }, id: \.self) { theme in
                        Button { selection = theme } label: {
                            ThemeCard(theme: theme, selected: selection == theme)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(theme.rawValue.capitalized))
                        .accessibilityValue(theme.palette.scheme == .dark ? "Dark" : "Light")
                        .accessibilityAddTraits(selection == theme ? .isSelected : [])
                        .accessibilityIdentifier("theme-\(theme.rawValue)")
                    }
                }
            }
            .padding(16)
        }
        .primerScreen()
        .navigationTitle("Themes")
        // The system's own title keeps the old theme's colour for a moment, dark on dark or light on light.
        .toolbar {
            FlatToolbarItem(.principal) {
                Text("Themes")
                    .font(.geist(17, .semibold))
                    .foregroundStyle(palette.text)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }
}

private struct ThemeCard: View {
    let theme: ByheartTheme
    let selected: Bool

    var body: some View {
        let colors = theme.palette
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(theme.rawValue.capitalized).font(.geist(18, .semibold))
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 18, weight: .medium))
                }
            }
            .foregroundStyle(colors.text)
            .padding(.horizontal, 13)
            .padding(.top, 12)
            if let art = theme.art { ThemeSheet(art: art, colors: colors).frame(height: 80) }
        }
        .background(colors.canvas)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(selected ? colors.text : colors.text.opacity(0.17), lineWidth: selected ? 2 : 1)
        }
        .contentShape(shape)
    }
}

private struct ThemeSheet: View {
    let art: ThemeArt
    let colors: ThemePalette

    var body: some View {
        Canvas { context, size in
            var primary = Path(), accent = Path()
            for dot in art.dots(width: size.width, height: size.height) {
                let circle = CGRect(x: dot.x - dot.radius, y: dot.y - dot.radius, width: 2 * dot.radius, height: 2 * dot.radius)
                if dot.isAccent { accent.addEllipse(in: circle) } else { primary.addEllipse(in: circle) }
            }
            context.fill(primary, with: .color(colors.primary))
            context.fill(accent, with: .color(colors.accent))
        }
        .accessibilityHidden(true)
    }
}

extension ByheartTheme {
    /// System follows the iPhone and has no card of its own.
    var art: ThemeArt? {
        switch self {
        case .system: nil
        case .ember: .ember
        case .tide: .tide
        case .moss: .moss
        case .clay: .clay
        case .dusk: .dusk
        case .fern: .fern
        case .cherry: .cherry
        case .saffron: .saffron
        case .abyss: .abyss
        case .bloom: .bloom
        }
    }
}
