import Foundation

/// The dots along the bottom of the voice bar: how high each column stands, and how bright each dot is.
/// A port of the field in the `voice-bar` web component. It draws nothing itself.
public struct DotField: Sendable {
    public enum Phase: Sendable { case idle, listening, writing }

    /// Dots are small squares, 3 points wide and 5 apart.
    public static let pitch = 5.0
    public static let dot = 3.0
    public static let corner = 0.8

    private static let rippleTime = 1.1
    /// The dots get dimmer away from the middle, in steps.
    private static let bands = [1, 0.8, 0.62, 0.48, 0.36]

    public private(set) var heights: [Double] = []
    private var rows = 0
    private var level = 0.0
    private var last: Double?
    private var middle = 0.0

    public init() {}

    /// How much of the field is lit, for the glow behind it.
    public var energy: Double {
        heights.isEmpty || rows == 0 ? 0 : min(1, heights.reduce(0, +) / (Double(heights.count * rows) * 0.18))
    }

    public static func count(in length: Double) -> Int { max(0, Int((length + pitch - dot) / pitch)) }

    /// Where the first column starts, so that all of them sit in the middle.
    public static func left(in width: Double) -> Double {
        (width - (Double(count(in: width)) * pitch - pitch + dot)) / 2
    }

    /// Moves the field on to `time`, in seconds. `since` is when the phase began, and `ripple` when the last ripple started.
    public mutating func step(
        to time: Double, columns: Int, rows: Int, phase: Phase, since: Double = 0,
        sound: Sound = .silence, ripple: Double? = nil, isStill: Bool = false
    ) {
        if heights.count != columns { heights = Array(repeating: 0, count: columns) }
        self.rows = rows
        // The component eases once per frame at 60 a second. This keeps its pace at any frame rate.
        let frames = min(6, max(0, (time - (last ?? time - 1 / 60)) * 60))
        last = time
        let rise = 1 - pow(0.6, frames), fall = 1 - pow(0.92, frames)
        level = max(level * pow(0.85, frames), sound.level)

        let width = Double(columns), height = Double(rows)
        middle = width / 2 + (isStill || phase != .listening ? 0 : sin(time * 0.6) * width * 0.06)
        let sweep = (((time - since) * 0.75).truncatingRemainder(dividingBy: 1.25) - 0.12) * width
        let age = ripple.map { time - $0 }.flatMap { !isStill && $0 >= 0 && $0 < Self.rippleTime ? $0 : nil }

        for column in heights.indices {
            let x = Double(column)
            var target = 0.0
            switch phase {
            case .idle: break
            case .listening:
                let distance = (x - middle) / (width * 0.26)
                let band = sound.band(at: abs(x - middle) / (width / 2))
                target = 0.8 + exp(-distance * distance) * height * (0.3 + level * 0.75) * (0.55 + 0.45 * band)
            case .writing:
                let distance = (x - sweep) / (width * 0.11)
                target = exp(-distance * distance) * height * 0.75 * (0.7 + 0.3 * sin(time * 11 + Self.noise(x, 3) * 6.3))
                if Self.noise(x, (time * 6).rounded(.down)) > 0.8 { target += 0.9 }
            }
            if let age {
                let distance = (abs(x - width / 2) - age * width * 0.9) / (width * 0.06)
                target += exp(-distance * distance) * height * 0.7 * (1 - age / Self.rippleTime)
            }
            target = min(height, target)
            heights[column] += (target - heights[column]) * (target > heights[column] ? rise : fall)
        }
    }

    /// Calls `put` with the column, the row counted from the bottom, and the opacity of every lit dot.
    public func dots(at time: Double, _ put: (Int, Int, Double) -> Void) {
        let tick = (time * 9).rounded(.down)
        for (column, height) in heights.enumerated() where height >= 0.05 {
            let x = Double(column)
            let away = abs(x - middle) / (Double(heights.count) / 2) + (Self.noise(x, 7) - 0.5) * 0.14
            let band = Self.bands[Int(min(0.999, max(0, away)) * Double(Self.bands.count))]
            for row in 0..<min(rows, Int(height.rounded(.up)) + 3) {
                let y = Double(row)
                if y < height {
                    put(column, row, band * (1 - y / Double(rows) * 0.65) * min(1, height - y))
                } else if Self.noise(x * 7 + y, tick) > 0.9 {
                    // Sparks above the crest.
                    put(column, row, band * 0.35)
                }
            }
        }
    }

    /// The same number from 0 to 1 every time for the same place.
    static func noise(_ x: Double, _ y: Double) -> Double {
        let wave = sin(x * 127.1 + y * 311.7) * 43758.5453
        return wave - wave.rounded(.down)
    }
}

/// How loud a moment of sound is, overall and from low to high pitch, all from 0 to 1.
public struct Sound: Equatable, Sendable {
    public static let silence = Sound(level: 0, bands: [])

    public let level: Double
    public let bands: [Double]

    public init(level: Double, bands: [Double]) {
        self.level = level
        self.bands = bands
    }

    private static let window = 256
    private static let bins = 2...40

    /// Reads the pitches a voice covers, about 400 to 7500 Hz, on the scale the web component's analyser uses.
    public init(samples: [Float]) {
        guard samples.count >= Self.window else { self = .silence; return }
        // The loudest of a few short moments, so a brief sound in a long buffer still shows.
        let starts = Set((0..<4).map { (samples.count - Self.window) * $0 / 3 })
        var loudest = [Double](repeating: 0, count: Self.bins.count)
        for start in starts {
            for (index, bin) in Self.bins.enumerated() {
                loudest[index] = max(loudest[index], Self.strength(of: bin, in: samples[start..<start + Self.window]))
            }
        }
        self.init(level: min(1, loudest.reduce(0, +) / Double(loudest.count) * 1.8), bands: loudest)
    }

    /// `place` runs from 0, low, to 1, high.
    public func band(at place: Double) -> Double {
        bands.isEmpty ? 0 : bands[Int(min(1, max(0, place)) * Double(bands.count - 1))]
    }

    /// One frequency by Goertzel's method, with -100 dB as 0 and -30 dB as 1.
    private static func strength(of bin: Int, in samples: ArraySlice<Float>) -> Double {
        let turn = 2 * Double.pi / Double(window)
        let factor = 2 * cos(turn * Double(bin))
        var before = 0.0, last = 0.0
        for (index, sample) in samples.enumerated() {
            let shape = 0.5 - 0.5 * cos(turn * Double(index))
            (before, last) = (last, Double(sample) * shape + factor * last - before)
        }
        let power = max(0, before * before + last * last - factor * before * last)
        let decibels = 20 * log10(max(power.squareRoot() / Double(window), 1e-9))
        return min(1, max(0, (decibels + 100) / 70))
    }
}
