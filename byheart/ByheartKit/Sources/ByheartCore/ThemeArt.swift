import Foundation

/// The dots on a theme's card and on pictures of quotes: a soft sheet folded over itself, with a few stars around it.
/// Dots grow where the sheet turns back and lies double, and shrink where it runs flat. It draws nothing itself.
public struct ThemeArt: Sendable {
    public struct Dot: Equatable, Sendable {
        public let x, y, radius: Double
        public let isAccent: Bool
    }

    public static let pitch = 3.4
    /// How many threads the sheet is woven from.
    private static let threads = 160

    /// The middle of the sheet at even steps from left to right, from 0 at the top to 1 at the bottom.
    let middle: [Double]
    /// How far the sheet opens at the same steps.
    let opening: [Double]
    /// Which folds it has.
    let seed: Double
    /// The part of the threads in the second colour.
    let accent: ClosedRange<Double>
    /// Where the light on the sheet starts.
    private let glow: Double
    /// Where each thread lies in the sheet, from about -1 to 1. The threads turn back a few times, and drift along the card.
    private let waves: [(size: Double, turns: Double, drift: Double, start: Double)]

    init(middle: [Double], opening: [Double], seed: Double, accent: ClosedRange<Double> = 0.47...0.63) {
        self.middle = middle
        self.opening = opening
        self.seed = seed
        self.accent = accent
        glow = Self.chance(seed * 5.31 + 0.7)
        waves = [(0.62, 0.8, 0.3), (0.34, 1.7, -0.55), (0.12, 0.6, 1.9)].enumerated().map { number, wave in
            (wave.0, wave.1, wave.2, Self.chance(seed * 12.9898 + Double(number + 1) * 78.233))
        }
    }

    /// In the order to draw them, `pitch` apart.
    public func dots(width: Double, height: Double, pitch: Double = pitch) -> [Dot] {
        guard width > 0, height > 0 else { return [] }
        let columns = Int(width / pitch) + 1, rows = Int(height / pitch) + 1
        guard columns > 4, rows > 4 else { return [] }
        // The same threads spread over more rows need more ink. This is 1 on a theme's card.
        let ink = height / pitch * Self.pitch / 80
        /// Dots this large close the gaps between them.
        func radius(_ tone: Double) -> Double { pitch * 0.76 * min(1, pow(tone * ink, 0.95)) }
        let left = (width - Double(columns - 1) * pitch) / 2
        var under: [Dot] = [], over: [Dot] = []
        var isTaken = Array(repeating: false, count: columns * rows)
        for column in 0..<columns {
            let x = left + Double(column) * pitch
            let tones = tones(at: x / width, height: height / pitch, rows: rows)
            for row in 0..<rows {
                let y = Double(row) * pitch
                let first = radius(tones.first[row] * 8.2), second = radius(tones.second[row] * 11.5)
                // One dot in each place, as in print. Only on solid colour do the small ones of the second colour lie on top.
                let isSolid = first > pitch * 0.66, hasSecond = second > 0.3 && (isSolid || second > first * 0.6)
                if first > 0.3, !hasSecond || isSolid && second < pitch * 0.62 {
                    under.append(Dot(x: x, y: y, radius: first, isAccent: false))
                }
                if hasSecond { over.append(Dot(x: x, y: y, radius: second, isAccent: true)) }
                isTaken[column * rows + row] = first > 0.3 || hasSecond
            }
        }
        return under + over + stars(columns: columns, rows: rows, left: left, pitch: pitch, isTaken: isTaken)
    }

    /// How much of the sheet lies over each row at one place across the card. The height counts in rows.
    private func tones(at across: Double, height: Double, rows: Int) -> (first: [Double], second: [Double]) {
        var first = Array(repeating: 0.0, count: rows), second = first
        let middle = Self.smooth(middle, at: across), opening = Self.smooth(opening, at: across)
        for thread in 0..<Self.threads {
            let place = (Double(thread) + 0.5) / Double(Self.threads)
            let fold = waves.reduce(0) { $0 + $1.size * sin(2 * .pi * ($1.turns * place + $1.drift * across + $1.start)) }
            let row = (middle + opening * fold) * height
            // The light wanders over the sheet, so a ridge is heavy in one place and fine in another. The loose edges are thin.
            let light = 1 + 0.55 * sin(2 * .pi * (1.1 * place - 0.9 * across + glow))
            let weight = light * (0.35 + 0.65 * min(1, min(place, 1 - place) / 0.12)) / Double(Self.threads)
            let reach = 7.0
            // Near the edge of a high sheet, a thread can lie far below the last row.
            let start = max(0, Int((row - reach).rounded(.up))), end = max(start, min(rows, Int((row + reach).rounded(.up))))
            for near in start..<end {
                let distance = abs(Double(near) - row), halo = 1 - distance / reach
                let tone = weight * (0.8 * max(0, 1 - distance / 1.2) + 0.13 * halo * halo)
                if accent.contains(place) { second[near] += tone } else { first[near] += tone }
            }
        }
        return (first, second)
    }

    /// Up to seven, on the same grid, away from the sheet and from each other.
    private func stars(columns: Int, rows: Int, left: Double, pitch: Double, isTaken: [Bool]) -> [Dot] {
        var dots: [Dot] = [], places: [(column: Int, row: Int)] = []
        for attempt in 0..<140 where places.count < 7 {
            let column = 2 + Int(Self.chance(seed * 41.3 + Double(attempt) * 17.17) * Double(columns - 4))
            let row = 1 + Int(Self.chance(seed * 23.9 + Double(attempt) * 31.71) * Double(rows - 2))
            let kind = places.count % 3, room = kind == 0 ? 3 : 2
            let around = (max(0, column - room)...min(columns - 1, column + room)).contains { near in
                (max(0, row - room)...min(rows - 1, row + room)).contains { isTaken[near * rows + $0] }
            }
            // The upper point of a large star would be cut in half at the edge.
            guard !around, kind > 0 || row > 1, !places.contains(where: { hypot(Double($0.column - column), Double($0.row - row)) < 7 }) else { continue }
            places.append((column, row))
            func add(_ right: Int, _ down: Int, _ radius: Double) {
                dots.append(Dot(x: left + Double(column + right) * pitch, y: Double(row + down) * pitch, radius: radius * pitch / Self.pitch, isAccent: true))
            }
            add(0, 0, [1.55, 1.2, 0.8][kind])
            if kind == 0 { for (right, down) in [(1, 0), (-1, 0), (0, 1), (0, -1)] { add(right, down, 0.75) } }
        }
        return dots
    }

    /// A smooth line through all of the points.
    private static func smooth(_ points: [Double], at across: Double) -> Double {
        let place = min(1, max(0, across)) * Double(points.count - 1), index = min(Int(place), points.count - 2)
        let a = points[max(index - 1, 0)], b = points[index], c = points[index + 1], d = points[min(index + 2, points.count - 1)]
        let part = place - Double(index)
        return b + 0.5 * part * (c - a + part * (2 * a - 5 * b + 4 * c - d + part * (3 * (b - c) + d - a)))
    }

    /// Always the same number from 0 to 1 for the same input.
    private static func chance(_ input: Double) -> Double {
        let value = sin(input) * 43758.5453
        return value - value.rounded(.down)
    }
}

public extension ThemeArt {
    static let cinder = ThemeArt(middle: [0.88, 0.80, 0.62, 0.46, 0.36], opening: [0.18, 0.32, 0.26, 0.34, 0.30], seed: 12)
    static let saltwater = ThemeArt(middle: [0.62, 0.44, 0.46, 0.58, 0.82], opening: [0.38, 0.22, 0.38, 0.34, 0.18], seed: 26)
    static let firefly = ThemeArt(middle: [0.38, 0.58, 0.72, 0.62, 0.44], opening: [0.34, 0.36, 0.24, 0.34, 0.34], seed: 22)
    static let fresco = ThemeArt(middle: [0.86, 0.74, 0.50, 0.44, 0.64], opening: [0.18, 0.32, 0.38, 0.30, 0.34], seed: 10)
    static let nocturne = ThemeArt(middle: [0.34, 0.44, 0.58, 0.70, 0.82], opening: [0.24, 0.30, 0.42, 0.28, 0.16], seed: 3)
    static let glasshouse = ThemeArt(middle: [0.76, 0.78, 0.64, 0.54, 0.36], opening: [0.30, 0.26, 0.34, 0.38, 0.28], seed: 11)
    static let velvet = ThemeArt(middle: [0.84, 0.56, 0.52, 0.54, 0.68], opening: [0.44, 0.40, 0.36, 0.22, 0.26], seed: 9)
    static let solstice = ThemeArt(middle: [0.40, 0.48, 0.70, 0.68, 0.46], opening: [0.32, 0.32, 0.30, 0.36, 0.32], seed: 21)
    static let undertow = ThemeArt(middle: [0.86, 0.68, 0.48, 0.48, 0.72], opening: [0.24, 0.30, 0.37, 0.34, 0.28], seed: 5)
    static let daydream = ThemeArt(middle: [0.30, 0.50, 0.58, 0.72, 0.56], opening: [0.24, 0.36, 0.34, 0.26, 0.36], seed: 4)
}
