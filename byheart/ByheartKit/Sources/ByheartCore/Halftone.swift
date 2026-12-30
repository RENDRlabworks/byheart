import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A slowly drifting cloud printed in dots, for the quote of the day. It gathers at the bottom right
/// and thins out towards the top and the left, where the words are.
public enum Halftone {
    public static let step = 6.0
    private static let largest = 0.6

    /// The radius of the dot at a point, or nil where nothing shows. `seed` picks the shape of the cloud,
    /// and dots keep their distance from `words`.
    public static func radius(x: Double, y: Double, width: Double, height: Double, time: Double, seed: Double, words: CGRect? = nil) -> Double? {
        let distance = words.map { words in
            let across = max(words.minX - x, x - words.maxX, 0), down = max(words.minY - y, y - words.maxY, 0)
            return (across * across + down * down).squareRoot()
        } ?? .infinity
        let edge = ease((x / width - 0.26) / 0.5) * ease(y / height / 0.62) * ease((distance - 6) / 32)
        guard edge > 0 else { return nil }
        let u = x / 88 + seed, v = y / 88 + seed
        let cloud = 0.72 * smooth(u + time * 0.1, v + time * 0.05) + 0.28 * smooth(u * 2.1 - time * 0.07 + 9, v * 2.1 + time * 0.11 + 4)
        let radius = step * largest * (ease((cloud - 0.2) / 0.55) * edge).squareRoot()
        return radius < 0.45 ? nil : radius
    }

    /// A different cloud for each quote, the same one every time.
    public static func seed(for id: UUID) -> Double {
        withUnsafeBytes(of: id.uuid) { $0.reduce(0) { ($0 * 31 + Double($1)).truncatingRemainder(dividingBy: 997) } }
    }

    private static func ease(_ value: Double) -> Double {
        let value = min(1, max(0, value))
        return value * value * (3 - 2 * value)
    }

    /// Random values at whole numbers, blended in between.
    private static func smooth(_ x: Double, _ y: Double) -> Double {
        let left = x.rounded(.down), top = y.rounded(.down)
        let across = ease(x - left), down = ease(y - top)
        func blend(_ row: Double) -> Double {
            let start = DotField.noise(left, row)
            return start + (DotField.noise(left + 1, row) - start) * across
        }
        let above = blend(top)
        return above + (blend(top + 1) - above) * down
    }
}
