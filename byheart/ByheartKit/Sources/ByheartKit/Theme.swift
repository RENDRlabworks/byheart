import CoreText
import SwiftUI
import UIKit

/// Colours from GitHub's Primer light and dark themes (@primer/primitives 11).
public enum Primer {
    public static let canvas = adaptive(0xFFFFFF, 0x0D1117)
    public static let canvasSubtle = adaptive(0xF6F8FA, 0x151B23)
    public static let control = adaptive(0xF6F8FA, 0x212830)
    public static let controlPressed = adaptive(0xE6EAEF, 0x2A313C)

    public static let text = adaptive(0x1F2328, 0xF0F6FC)
    public static let textMuted = adaptive(0x59636E, 0x9198A1)
    public static let textDisabled = adaptive(0x818B98, 0x656C76)

    public static let border = adaptive(0xD1D9E0, 0x3D444D)
    public static let borderMuted = adaptive(0xD1D9E0, 0x3D444D, opacity: (0.7, 0.7))

    public static let accent = adaptive(0x0969DA, 0x4493F8)
    public static let accentFill = adaptive(0x0969DA, 0x1F6FEB)

    public static let danger = adaptive(0xD1242F, 0xFA5E55)
    public static let dangerFill = adaptive(0xCF222E, 0xDA3633)
    public static let dangerSoft = adaptive(0xFFEBE9, 0xF85149, opacity: (1, 0.1))
    public static let dangerBorder = adaptive(0xFF8182, 0xF85149, opacity: (0.4, 0.4))

    public static let attention = adaptive(0x9A6700, 0xD29922)
    public static let attentionSoft = adaptive(0xFFF8C5, 0xBB8009, opacity: (1, 0.15))
    public static let attentionBorder = adaptive(0xD4A72C, 0xBB8009, opacity: (0.4, 0.4))

    /// Behind matched words in search results.
    public static let highlight = adaptive(0xFFF1A3, 0xBB8009, opacity: (1, 0.45))

    /// The second colour of the ribbon in pictures.
    static let ribbon = adaptive(0x80CCFF, 0xA5D6FF)

    public static let radius: CGFloat = 6

    private static func adaptive(_ light: UInt32, _ dark: UInt32, opacity: (light: CGFloat, dark: CGFloat) = (1, 1)) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let hex = isDark ? dark : light
            return UIColor(
                red: CGFloat(hex >> 16 & 0xFF) / 255,
                green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: isDark ? opacity.dark : opacity.light
            )
        })
    }
}

public enum Geist: String, CaseIterable, Sendable {
    case regular = "Geist-Regular"
    case medium = "Geist-Medium"
    case semibold = "Geist-SemiBold"

    /// Fonts ship inside the package, so both the app and the extension register them at launch.
    public static func register() { _ = registered }
    private static let registered: Void = registerFonts(allCases.map(\.rawValue))
}

/// The words of a quote in a picture or the large widget. One setting of the variable font, with its plain letters instead of the curly ones.
enum Fraunces: String, CaseIterable {
    case regular = "Fraunces-Quote"
    case italic = "Fraunces-QuoteItalic"

    /// Only pictures and the large widget need these, so nothing loads them before the first one.
    static func register() { _ = registered }
    private static let registered: Void = registerFonts(allCases.map(\.rawValue))
}

private func registerFonts(_ names: [String]) {
    for name in names {
        guard let url = Bundle.module.url(forResource: name, withExtension: "ttf") else {
            assertionFailure("Missing font \(name)")
            continue
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}

public extension Font {
    /// Geist at a size that still follows the reader's text size setting.
    static func geist(_ size: CGFloat, _ face: Geist = .regular) -> Font {
        let style: TextStyle = switch size {
        case 20...: .title3
        case 15...: .body
        case 13...: .footnote
        default: .caption
        }
        return .custom(face.rawValue, size: size, relativeTo: style)
    }
}

public enum PrimerChrome {
    /// Keep the font global. Each SwiftUI screen provides the current bar background and tint.
    @MainActor
    public static func apply() {
        func font(_ face: Geist) -> UIFont {
            let base = UIFont(name: face.rawValue, size: 17) ?? .systemFont(ofSize: 17)
            return UIFontMetrics(forTextStyle: .headline).scaledFont(for: base, maximumPointSize: 23)
        }
        let button = UIBarButtonItemAppearance(style: .plain)
        button.normal.titleTextAttributes = [.font: font(.regular)]
        let bar = UINavigationBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.shadowColor = .clear
        bar.titleTextAttributes = [.font: font(.semibold)]
        bar.buttonAppearance = button
        bar.backButtonAppearance = button
        let proxy = UINavigationBar.appearance()
        proxy.standardAppearance = bar
        proxy.scrollEdgeAppearance = bar
        proxy.compactAppearance = bar
    }
}
