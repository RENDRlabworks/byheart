import ByheartCore
import SwiftUI

/// Named after books, plays and poems. The raw values are the names from before: they are what is stored on
/// the device and shared with the extension, so they never change. System keeps the original adaptive appearance.
public enum ByheartTheme: String, CaseIterable, Sendable {
    case system
    case inferno = "ember", lighthouse = "tide", walden = "moss", verona = "clay", midsummer = "dusk"
    case arden = "fern", scarlet = "cherry", eldorado = "saffron", nautilus = "abyss", wonderland = "bloom"

    public static let key = "byheart.theme"

    /// As shown in the app.
    public var name: String { String(describing: self).capitalized }

    @MainActor public static let defaults: UserDefaults = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "ByheartAppGroup") as? String,
              !group.isEmpty, FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
        else { return .standard }
        return UserDefaults(suiteName: group) ?? .standard
    }()

    @MainActor public static var saved: ByheartTheme {
        ByheartTheme(rawValue: defaults.string(forKey: key) ?? "") ?? .system
    }

    public var palette: ThemePalette {
        switch self {
        case .system: .system
        case .inferno: .init(.dark, art: .inferno, background: 0x140E0B, surface: 0x221813, primary: 0xFF6A1A, accent: 0xFFC46B, text: 0xFBF1E8)
        case .lighthouse: .init(.light, art: .lighthouse, background: 0xEEF5F7, surface: 0xFFFFFF, primary: 0x1F5BD8, accent: 0x2EC4B6, text: 0x0D1B2A)
        case .walden: .init(.dark, art: .walden, background: 0x0F1511, surface: 0x1A231C, primary: 0xA3E35F, accent: 0xF2D366, text: 0xEEF4EA)
        case .verona: .init(.light, art: .verona, background: 0xF7F1E8, surface: 0xFFFCF7, primary: 0xC2410C, accent: 0x2F6E5E, text: 0x1E1A16)
        case .midsummer: .init(.dark, art: .midsummer, background: 0x16112A, surface: 0x231B3F, primary: 0x9277FF, accent: 0xFF7EB8, text: 0xF4EFFF)
        case .arden: .init(.light, art: .arden, background: 0xEDF6EF, surface: 0xFBFEFB, primary: 0x0B7A52, accent: 0x93E9C0, text: 0x0D1F16)
        case .scarlet: .init(.dark, art: .scarlet, background: 0x170B0F, surface: 0x27141B, primary: 0xFF3355, accent: 0xFFB3BF, text: 0xFFF0F3)
        case .eldorado: .init(.light, art: .eldorado, background: 0xFFF8E5, surface: 0xFFFDF7, primary: 0xECA400, accent: 0x2B3990, text: 0x221B0E, tint: 0x2B3990)
        case .nautilus: .init(.dark, art: .nautilus, background: 0x06111B, surface: 0x0E1D2B, primary: 0x22C7EE, accent: 0xFF8A78, text: 0xE7F7FB)
        case .wonderland: .init(.light, art: .wonderland, background: 0xFFF1F6, surface: 0xFFFFFF, primary: 0xD92A75, accent: 0xFF9B42, text: 0x2B0F1E, tint: 0xCB246B)
        }
    }
}

public extension EnvironmentValues {
    @Entry var byheartPalette: ThemePalette = .system
}

/// Five source colours. Derive the other interface roles here so readers, forms and sheets agree.
public struct ThemePalette: Sendable {
    public let scheme: ColorScheme?
    public let canvas, surface, primary, accent, text: Color
    public let tint, onPrimary, onAccent: Color
    /// The folded ribbon on the theme's card and in pictures, and its second colour.
    public let art: ThemeArt
    public let ribbon: Color
    /// The source in a picture. The second colour where it can be read, or else that of links.
    let source: Color

    public static let system = ThemePalette()

    private init() {
        scheme = nil
        canvas = Primer.canvas
        surface = Primer.canvas
        primary = Primer.accentFill
        accent = Primer.highlight
        text = Primer.text
        tint = Primer.accent
        onPrimary = .white
        onAccent = Primer.text
        art = .walden
        ribbon = Primer.ribbon
        source = Primer.accent
    }

    fileprivate init(_ scheme: ColorScheme, art: ThemeArt, background: UInt32, surface: UInt32, primary: UInt32,
                     accent: UInt32, text: UInt32, tint: UInt32? = nil) {
        self.scheme = scheme
        canvas = Color(srgb: background)
        self.surface = Color(srgb: surface)
        self.primary = Color(srgb: primary)
        self.accent = Color(srgb: accent)
        self.text = Color(srgb: text)
        // Eldorado and Wonderland need stronger link text than their unmodified primary on the canvas.
        self.tint = Color(srgb: tint ?? primary)
        onPrimary = Self.ink(over: primary)
        onAccent = Self.ink(over: accent)
        self.art = art
        ribbon = self.accent
        source = Self.contrast(accent, background) >= 4.5 ? self.accent : self.tint
    }

    /// Pick the higher-contrast ink for filled controls and highlighted words.
    private static func ink(over hex: UInt32) -> Color {
        contrast(hex, 0x000000) >= contrast(hex, 0xFFFFFF) ? .black : .white
    }

    private static func contrast(_ one: UInt32, _ two: UInt32) -> Double {
        func linear(_ channel: UInt32) -> Double {
            let value = Double(channel & 255) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func luminance(_ hex: UInt32) -> Double {
            0.2126 * linear(hex >> 16) + 0.7152 * linear(hex >> 8) + 0.0722 * linear(hex)
        }
        let (first, second) = (luminance(one) + 0.05, luminance(two) + 0.05)
        return max(first, second) / min(first, second)
    }

    public var textMuted: Color { scheme == nil ? Primer.textMuted : text.opacity(0.72) }
    public var border: Color { scheme == nil ? Primer.border : text.opacity(0.19) }
    public var subtle: Color { scheme == nil ? Primer.canvasSubtle : surface }
    public var header: Color { scheme == nil ? Primer.canvasSubtle : primary.opacity(0.09) }
    var control: Color { scheme == nil ? Primer.control : surface }
    var controlPressed: Color { scheme == nil ? Primer.controlPressed : primary.opacity(0.16) }
    var textDisabled: Color { scheme == nil ? Primer.textDisabled : text.opacity(0.45) }
}

private extension Color {
    init(srgb hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255,
                  green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
