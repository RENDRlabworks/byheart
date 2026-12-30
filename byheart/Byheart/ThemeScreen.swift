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
            ThemeRibbon(theme: theme, colors: colors).frame(height: 72)
        }
        .background(colors.canvas)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(selected ? colors.text : colors.text.opacity(0.17), lineWidth: selected ? 2 : 1)
        }
        .contentShape(shape)
    }
}

/// Draw the sample at the card's actual width, keeping the dot grid crisp at any display scale.
private struct ThemeRibbon: View {
    let theme: ByheartTheme
    let colors: ThemePalette

    var body: some View {
        Canvas { context, size in
            guard size.width > 0 else { return }
            let step: CGFloat = 3.5
            var primary = Path()
            var accent = Path()
            for x in stride(from: CGFloat.zero, through: size.width + step, by: step) {
                let u = x / size.width
                let center = curve(at: u) * size.height
                let thread = center + 7 * sin(6 * u + 0.7)
                for y in stride(from: CGFloat.zero, through: size.height + step, by: step) {
                    let reach = max(0, 1 - abs(y - center) / 27)
                    guard reach > 0 else { continue }
                    let radius = min(2.6, 3.6 * reach * reach)
                    let dot = CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
                    if abs(y - thread) < 3.8 {
                        accent.addEllipse(in: dot)
                    } else {
                        primary.addEllipse(in: dot)
                    }
                }
            }
            for u: CGFloat in [0.15, 0.71, 0.92] {
                let x = u * size.width
                let y = size.height * (curve(at: u) > 0.5 ? 0.2 : 0.8)
                accent.addEllipse(in: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3))
                if u < 0.9 {
                    for delta: CGFloat in [-4, 4] {
                        accent.addEllipse(in: CGRect(x: x + delta - 0.7, y: y - 0.7, width: 1.4, height: 1.4))
                        accent.addEllipse(in: CGRect(x: x - 0.7, y: y + delta - 0.7, width: 1.4, height: 1.4))
                    }
                }
            }
            context.fill(primary, with: .color(colors.primary))
            context.fill(accent, with: .color(colors.accent))
        }
        .accessibilityHidden(true)
    }

    private func curve(at x: CGFloat) -> CGFloat {
        switch theme {
        case .ember: 0.80 - 0.57 * x
        case .tide: 0.53 - 0.23 * sin(4.6 * x - 0.35)
        case .moss: 0.21 + 0.53 * sin(2.7 * x)
        case .clay: 0.61 + 0.29 * cos(4.7 * x + 0.1)
        case .dusk: 0.23 + 0.54 * sin(1.75 * x)
        case .fern: 0.73 - 0.46 * x * x * x
        case .cherry: 0.55 - 0.22 * sin(4.8 * x - 0.9)
        case .saffron: 0.49 - 0.22 * cos(5.1 * x)
        case .abyss: 0.69 - 0.44 * sin(2.95 * x)
        case .bloom: 0.45 + 0.26 * sin(3.5 * x - 1.1)
        case .system: 0.5
        }
    }
}
