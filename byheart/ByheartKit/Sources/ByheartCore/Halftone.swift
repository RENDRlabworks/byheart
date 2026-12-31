import Foundation

/// A slowly drifting cloud drawn in the same small squares as the voice bar, for the quote of the day
/// and for pictures of quotes. It covers all of them. It stays faint behind the words and gathers strength
/// at the bottom right, where there are none.
public enum Halftone {
    /// How strong a square can get, behind the words and away from them.
    public static let behindWords = 0.32
    public static let strongest = 0.58
    /// How far up from the bottom the strong part begins.
    public static let corner = 112.0

    /// Calls `put` with the column, the row counted from the bottom, and the opacity of every square that shows.
    /// `seed` picks the shape of the cloud. `wordsEnd` is where the author and source stop.
    public static func squares(
        width: Double, height: Double, time: Double, seed: Double, wordsEnd: Double = 0, corner: Double = corner,
        _ put: (Int, Int, Double) -> Void
    ) {
        let columns = DotField.count(in: width), rows = DotField.count(in: height)
        let left = DotField.left(in: width)
        let open = max(width * 0.38, wordsEnd - 18)
        for column in 0..<columns {
            let x = left + Double(column) * DotField.pitch
            for row in 0..<rows {
                // From the bottom up, so the last row always sits the same way on the edge.
                let up = Double(row) * DotField.pitch + DotField.dot + 1, y = height - up
                guard y >= 0 else { break }
                // Every square lets go at its own moment, so the edge crumbles like the crest of the voice bar.
                let own = (DotField.noise(Double(column), Double(row) + 50) - 0.5) * 0.18
                let strength = ease((cloud(x, y, time: time, seed: seed) - 0.36 - own) / 0.36)
                guard strength >= 0.04 else { continue }
                let room = ease((x - open) / (width * 0.45)) * ease((corner - up) / (corner / 1.4))
                put(column, row, strength * (behindWords + (strongest - behindWords) * room))
            }
        }
    }

    /// A moment when the cloud fills the corner well, for a picture, which has only one.
    public static func fullestTime(width: Double, height: Double, seed: Double, corner: Double = corner) -> Double {
        func light(at time: Double) -> Double {
            var sum = 0.0
            for x in stride(from: width * 0.62, to: width, by: 15) {
                for up in stride(from: 4, to: corner * 0.6, by: 15) {
                    sum += ease((cloud(x, height - up, time: time, seed: seed) - 0.36) / 0.36)
                }
            }
            return sum
        }
        let times = stride(from: 0.0, to: 96, by: 8).map { (time: $0, light: light(at: $0)) }
        return times.max { $0.light < $1.light }?.time ?? 0
    }

    /// A different cloud for each quote, the same one every time.
    public static func seed(for id: UUID) -> Double {
        withUnsafeBytes(of: id.uuid) { $0.reduce(0) { ($0 * 31 + Double($1)).truncatingRemainder(dividingBy: 997) } }
    }

    private static func cloud(_ x: Double, _ y: Double, time: Double, seed: Double) -> Double {
        let u = x / 92 + seed, v = y / 92 + seed
        return 0.72 * smooth(u + time * 0.1, v + time * 0.05) + 0.28 * smooth(u * 2.1 - time * 0.07 + 9, v * 2.1 + time * 0.11 + 4)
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
