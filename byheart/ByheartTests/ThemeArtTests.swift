import ByheartCore
import XCTest

final class ThemeArtTests: XCTestCase {
    private let all: [(name: String, art: ThemeArt)] = [
        ("cinder", .cinder), ("saltwater", .saltwater), ("firefly", .firefly), ("fresco", .fresco), ("nocturne", .nocturne),
        ("glasshouse", .glasshouse), ("velvet", .velvet), ("solstice", .solstice), ("undertow", .undertow), ("daydream", .daydream),
    ]
    /// As on an iPhone 17 Pro, and as wide as with very large text.
    private let widths = [179.0, 370.0]

    private func dots(_ art: ThemeArt, width: Double = 179) -> [ThemeArt.Dot] { art.dots(width: width, height: 80) }

    /// How thick the solid parts are in each eighth of the card, and how much that differs, as a share of the average.
    private func unevenness(_ dots: [ThemeArt.Dot], width: Double) -> Double {
        let columns = Double(Set(dots.map { ($0.x * 100).rounded() }).count) / 8
        let weights = (0..<8).map { part in
            Double(dots.count { min(7, Int($0.x / width * 8)) == part && $0.radius > ThemeArt.pitch * 0.66 }) / columns
        }
        let average = weights.reduce(0, +) / 8
        return (weights.reduce(0) { $0 + ($1 - average) * ($1 - average) } / 8).squareRoot() / average
    }

    /// A curve of the same thickness all the way comes to 0.11.
    func testTheSheetSwellsAndThins() {
        for (name, art) in all {
            for width in widths { XCTAssertGreaterThan(unevenness(dots(art, width: width), width: width), 0.14, "\(name) at \(width)") }
        }
    }

    func testTheSheetHasSolidRidgesAndOpenDots() {
        for (name, art) in all {
            let radii = dots(art).map(\.radius), count = Double(radii.count), pitch = ThemeArt.pitch
            // From here on dots close the gaps between them.
            let solid = Double(radii.count { $0 > pitch * 0.66 }) / count
            let open = Double(radii.count { $0 > pitch * 0.2 && $0 < pitch * 0.5 }) / count
            XCTAssertTrue((0.08...0.55).contains(solid), "\(name) is solid for \(solid)")
            XCTAssertGreaterThan(open, 0.25, "\(name) is open for \(open)")
        }
    }

    func testEveryStarIsWhole() {
        for (name, art) in all {
            for width in [150.0, 165, 180, 360] {
                let dots = art.dots(width: width, height: 80).filter(\.isAccent)
                // Only stars have dots of exactly this size.
                XCTAssertTrue(dots.allSatisfy { $0.radius != 0.75 || $0.y > $0.radius }, "\(name) cuts a star at \(width)")
            }
        }
    }

    /// Under a short quote, under a long one, and in a square.
    func testPicturesHaveTheSameSheetInMoreDots() {
        let pitch = 4.4
        for (name, art) in all {
            for height in [147.0, 56, 124] {
                let dots = art.dots(width: 360, height: height, pitch: pitch), count = Double(dots.count)
                let solid = Double(dots.count { $0.radius > pitch * 0.66 }) / count, second = Double(dots.count { $0.isAccent }) / count
                XCTAssertGreaterThan(count, 700 * height / 147, name)
                XCTAssertTrue((0.08...0.6).contains(solid), "\(name) is solid for \(solid) at \(height)")
                XCTAssertTrue((0.08...0.45).contains(second), "\(name) has \(second) at \(height)")
                XCTAssertTrue(dots.allSatisfy { $0.y >= 0 && $0.y <= height && $0.radius < pitch * 0.77 }, name)
            }
        }
    }

    /// Parts of a high sheet can lie far below its lower edge.
    func testASheetCanBeHigh() {
        for (name, art) in all {
            for height in stride(from: 150.0, through: 420, by: 30) {
                let dots = art.dots(width: 338, height: height, pitch: 4)
                XCTAssertTrue(!dots.isEmpty && dots.allSatisfy { $0.y >= 0 && $0.y <= height }, "\(name) at \(height)")
            }
        }
    }

    func testNothingTouchesTheTitle() {
        for (name, art) in all {
            for width in widths {
                for dot in dots(art, width: width) where dot.radius > 0.9 {
                    XCTAssertGreaterThan(dot.y, 1, "\(name) at \(width)")
                }
            }
        }
    }

    func testBothColorsShow() {
        for (name, art) in all {
            let dots = dots(art), second = Double(dots.count { $0.isAccent }) / Double(dots.count)
            XCTAssertTrue((0.1...0.45).contains(second), "\(name) has \(second)")
        }
    }

    /// Two dots of nearly the same size in one place would leave a thin ring of the lower one.
    func testNoDotHasARing() {
        for (name, art) in all {
            let places = Dictionary(grouping: dots(art), by: { [($0.x * 100).rounded(), ($0.y * 100).rounded()] })
            for dots in places.values where dots.count > 1 {
                XCTAssertEqual(dots.map(\.isAccent), [false, true], name)
                XCTAssertLessThan(dots[1].radius, dots[0].radius, name)
                XCTAssertGreaterThan(dots[0].radius, ThemeArt.pitch * 0.66, name)
            }
        }
    }

    func testEveryThemeHasItsOwnShapeAndKeepsIt() {
        for (index, first) in all.enumerated() {
            XCTAssertEqual(dots(first.art), dots(first.art), first.name)
            for second in all.dropFirst(index + 1) {
                XCTAssertNotEqual(dots(first.art), dots(second.art), "\(first.name) and \(second.name)")
            }
        }
    }

    func testACardWithoutRoomStaysEmpty() {
        XCTAssertEqual(ThemeArt.velvet.dots(width: 0, height: 80), [])
        XCTAssertEqual(ThemeArt.velvet.dots(width: 179, height: 5), [])
        XCTAssertEqual(ThemeArt.velvet.dots(width: -4, height: -4), [])
    }
}
