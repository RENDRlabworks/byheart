import ByheartCore
import ByheartKit
import SwiftUI
import XCTest

final class ThemeTests: XCTestCase {
    func testCatalogue() {
        let expected: [(ByheartTheme, ColorScheme, [UInt32])] = [
            (.cinder, .dark, [0x140E0B, 0x221813, 0xFF6A1A, 0xFFC46B, 0xFBF1E8]),
            (.saltwater, .light, [0xEEF5F7, 0xFFFFFF, 0x1F5BD8, 0x2EC4B6, 0x0D1B2A]),
            (.firefly, .dark, [0x0F1511, 0x1A231C, 0xA3E35F, 0xF2D366, 0xEEF4EA]),
            (.fresco, .light, [0xF7F1E8, 0xFFFCF7, 0xC2410C, 0x2F6E5E, 0x1E1A16]),
            (.nocturne, .dark, [0x16112A, 0x231B3F, 0x9277FF, 0xFF7EB8, 0xF4EFFF]),
            (.glasshouse, .light, [0xEDF6EF, 0xFBFEFB, 0x0B7A52, 0x93E9C0, 0x0D1F16]),
            (.velvet, .dark, [0x170B0F, 0x27141B, 0xFF3355, 0xFFB3BF, 0xFFF0F3]),
            (.solstice, .light, [0xFFF8E5, 0xFFFDF7, 0xECA400, 0x2B3990, 0x221B0E]),
            (.undertow, .dark, [0x06111B, 0x0E1D2B, 0x22C7EE, 0xFF8A78, 0xE7F7FB]),
            (.daydream, .light, [0xFFF1F6, 0xFFFFFF, 0xD92A75, 0xFF9B42, 0x2B0F1E]),
        ]
        XCTAssertEqual(ByheartTheme.allCases, [.system] + expected.map { $0.0 })
        XCTAssertNil(ByheartTheme.system.palette.scheme)
        for (theme, scheme, codes) in expected {
            let palette = theme.palette
            XCTAssertEqual(palette.scheme, scheme)
            let colors = codes.map { hex in
                Color(.sRGB, red: Double(hex >> 16) / 255,
                      green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
            }
            XCTAssertEqual([palette.canvas, palette.surface, palette.primary, palette.accent, palette.text],
                           colors, theme.name)
        }
    }

    /// A theme chosen before the names changed stays chosen.
    func testNewNamesForTheSameThemes() {
        XCTAssertEqual(ByheartTheme.allCases.map(\.name), [
            "System", "Cinder", "Saltwater", "Firefly", "Fresco", "Nocturne", "Glasshouse", "Velvet", "Solstice", "Undertow", "Daydream",
        ])
        XCTAssertEqual(ByheartTheme.allCases.map(\.rawValue), [
            "system", "ember", "tide", "moss", "clay", "dusk", "fern", "cherry", "saffron", "abyss", "bloom",
        ])
    }

    func testInkForLightAndDarkFills() {
        XCTAssertEqual(ByheartTheme.cinder.palette.onPrimary, .black)
        XCTAssertEqual(ByheartTheme.saltwater.palette.onPrimary, .white)
        XCTAssertEqual(ByheartTheme.glasshouse.palette.onAccent, .black)
        XCTAssertEqual(ByheartTheme.solstice.palette.onAccent, .white)
        XCTAssertEqual(ByheartTheme.solstice.palette.tint, ByheartTheme.solstice.palette.accent)
    }

    /// Words on top of the strongest square that can drift behind them.
    func testTheQuoteOfTheDayCanBeRead() {
        for theme in ByheartTheme.allCases {
            for scheme in [ColorScheme.light, .dark] {
                var environment = EnvironmentValues()
                environment.colorScheme = scheme
                func layer(_ color: Color, opacity: Double = 1, over below: [Double] = [0, 0, 0]) -> [Double] {
                    let color = color.resolve(in: environment), amount = Double(color.opacity) * opacity
                    return zip([color.red, color.green, color.blue], below).map { Double($0) * amount + $1 * (1 - amount) }
                }
                func luminance(_ color: [Double]) -> Double {
                    let linear = color.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
                    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
                }
                let palette = theme.palette
                let card = layer(palette.header, over: layer(palette.surface))
                let square = layer(palette.primary, opacity: Halftone.behindWords + Halftone.strongest / 12, over: card)
                let lights = [luminance(square), luminance(layer(palette.text, over: square))].sorted()
                XCTAssertGreaterThan((lights[1] + 0.05) / (lights[0] + 0.05), 4.5, "\(theme.name), \(scheme)")
            }
        }
    }
}
