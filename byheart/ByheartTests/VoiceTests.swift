import ByheartCore
import XCTest

final class VoiceTests: XCTestCase {
    // MARK: Transcript

    private func text(_ reports: (String, Bool)...) -> String {
        var transcript = Transcript()
        for (text, endsPhrase) in reports { transcript.hear(text, endsPhrase: endsPhrase) }
        return transcript.text
    }

    func testRevisedWordsReplaceEarlierOnes() {
        XCTAssertEqual(text(("We", false), ("We are watt", false), ("We are what we", false), ("", false)), "We are what we")
    }

    func testAPauseDoesNotLoseWhatCameBefore() {
        // Starts again with only the new words.
        XCTAssertEqual(text(("Begin at once to live,", true), ("and", false), ("and count each day", true), ("as", false), ("as a separate life.", true)),
                       "Begin at once to live, and count each day as a separate life.")
        // The same, without ever reporting the pause.
        XCTAssertEqual(text(("Begin at once to live", false), ("and", false), ("and count each day", false)), "Begin at once to live and count each day")
        // Carries on with everything so far.
        XCTAssertEqual(text(("Begin at once to live,", true), ("Begin at once to live, and", false), ("Begin at once to live, and count each day", true)),
                       "Begin at once to live, and count each day")
        // The final report repeats the last phrase, which must not be written twice.
        XCTAssertEqual(text(("Begin at once", true), ("to live", true), ("To live.", true)), "Begin at once To live.")
    }

    func testDictationFollowsWhatIsAlreadyThere() {
        XCTAssertEqual(Transcript.join("", "One"), "One")
        XCTAssertEqual(Transcript.join("One", "two"), "One two")
        XCTAssertEqual(Transcript.join("One\n", "two"), "One\ntwo")
        XCTAssertEqual(Transcript.join("One", ""), "One")
        XCTAssertEqual(Transcript.words("It\u{2019}s 5 o\u{2019}clock, l\u{2019}\u{00E9}t\u{00E9}."), ["it\u{2019}s", "5", "o\u{2019}clock", "l\u{2019}\u{00E9}t\u{00E9}"])
    }

    // MARK: Sound

    private func tone(_ frequency: Double, loudness: Double, count: Int = 4_800) -> [Float] {
        (0..<count).map { Float(sin(Double($0) * 2 * .pi * frequency / 48_000) * loudness) }
    }

    func testLoudAndQuietSound() {
        XCTAssertEqual(Sound(samples: []), .silence)
        XCTAssertEqual(Sound(samples: Array(repeating: 0, count: 4_800)).level, 0)
        let quiet = Sound(samples: tone(750, loudness: 0.001)), loud = Sound(samples: tone(750, loudness: 0.5))
        XCTAssertGreaterThan(loud.level, quiet.level)
        XCTAssertTrue(loud.bands.allSatisfy { (0...1).contains($0) })
        // 750 Hz is the fourth step of 187.5, and the bands begin at the second. Quieter, so its neighbours do not reach the top too.
        let clear = Sound(samples: tone(750, loudness: 0.05)).bands
        XCTAssertEqual(clear.firstIndex(of: clear.max()!), 2)
        XCTAssertGreaterThan(Sound(samples: tone(6_000, loudness: 0.1)).band(at: 0.8), Sound(samples: tone(750, loudness: 0.1)).band(at: 0.8))
    }

    // MARK: Dots

    private func run(_ field: inout DotField, _ phase: DotField.Phase, from start: Double, seconds: Double, rate: Double = 60, sound: Sound = .silence, ripple: Double? = nil, isStill: Bool = false) {
        for frame in 0...Int(seconds * rate) {
            field.step(to: start + Double(frame) / rate, columns: 74, rows: 14, phase: phase, since: start, sound: sound, ripple: ripple, isStill: isStill)
        }
    }

    private func lit(_ field: DotField, at time: Double) -> Int {
        var count = 0
        field.dots(at: time) { column, row, opacity in
            XCTAssertTrue((0..<74).contains(column) && (0..<14).contains(row) && (0...1).contains(opacity))
            count += 1
        }
        return count
    }

    func testTheFieldFollowsTheVoiceAndComesToRest() {
        XCTAssertEqual(DotField.count(in: 370), 74)
        let voice = Sound(samples: tone(750, loudness: 0.5))
        var field = DotField()
        run(&field, .idle, from: 0, seconds: 1)
        XCTAssertEqual(lit(field, at: 1), 0, "Nothing shows until someone talks")
        run(&field, .listening, from: 1, seconds: 1)
        let silent = field.energy
        run(&field, .listening, from: 2, seconds: 1, sound: voice)
        XCTAssertGreaterThan(field.energy, silent)
        XCTAssertGreaterThan(field.heights[37], field.heights[2], "Tallest in the middle")
        XCTAssertGreaterThan(lit(field, at: 3), 100)
        run(&field, .idle, from: 3, seconds: 1.9)
        XCTAssertEqual(lit(field, at: 4.9), 0, "Empty before the view stops redrawing")
    }

    func testTheSameHeightsAtAnyFrameRate() {
        var smooth = DotField(), slow = DotField()
        run(&smooth, .listening, from: 0, seconds: 0.5, rate: 120, isStill: true)
        run(&slow, .listening, from: 0, seconds: 0.5, rate: 30, isStill: true)
        XCTAssertEqual(smooth.heights[37], slow.heights[37], accuracy: 0.05)
    }

    func testARippleTravelsOutwards() {
        var field = DotField()
        run(&field, .idle, from: 0, seconds: 0.4, ripple: 0)
        XCTAssertGreaterThan(field.heights[37 + 22], field.heights[73])
        var still = DotField()
        run(&still, .idle, from: 0, seconds: 0.4, ripple: 0, isStill: true)
        XCTAssertEqual(still.heights.max(), 0)
    }

    // MARK: Picture

    func testAPictureHasOnePixelForEachSquare() {
        var picture = DotPicture(columns: 3, rows: 2, red: 1, green: 0.5, blue: 0)
        picture.light(column: 0, row: 0, opacity: 1)
        picture.light(column: 2, row: 1, opacity: 0.5)
        // Rows count from the bottom, pixels from the top. Places outside are left alone.
        for (column, row) in [(3, 0), (-1, 0), (0, 2), (0, -1)] { picture.light(column: column, row: row, opacity: 1) }
        XCTAssertEqual(picture.bytes, [
            0, 0, 0, 0, 0, 0, 0, 0, 128, 64, 0, 128,
            255, 128, 0, 255, 0, 0, 0, 0, 0, 0, 0, 0,
        ])
        // Colours outside what a pixel can hold, as a phone with a wide range of colours can have.
        var bright = DotPicture(columns: 1, rows: 1, red: 1.2, green: -0.1, blue: 1)
        bright.light(column: 0, row: 0, opacity: 3)
        XCTAssertEqual(bright.bytes, [255, 0, 255, 255])
    }

    // MARK: Halftone

    private struct Square {
        let x, y, strength: Double
    }

    private func squares(seed: Double, time: Double, wordsEnd: Double = 158) -> [Square] {
        var squares: [Square] = []
        Halftone.squares(width: 370, height: 246, time: time, seed: seed, wordsEnd: wordsEnd) { 
            let x = DotField.left(in: 370) + Double($0) * DotField.pitch, y = 246 - DotField.dot - 1 - Double($1) * DotField.pitch
            squares.append(Square(x: x, y: y, strength: $2))
        }
        return squares
    }

    func testTheCloudIsFaintBehindTheWords() {
        for id in (0..<20).map({ _ in UUID() }) {
            let seed = Halftone.seed(for: id)
            XCTAssertEqual(seed, Halftone.seed(for: id))
            var tops = 0, bottoms = 0, strongest = 0.0
            for time in stride(from: 0.0, to: 120, by: 6) {
                let squares = squares(seed: seed, time: time)
                XCTAssertGreaterThan(squares.count, 250, "Too little to see")
                for square in squares {
                    XCTAssertTrue(square.x >= 0 && square.x + DotField.dot <= 370 && square.y >= 0 && square.y + DotField.dot < 246)
                    XCTAssertLessThanOrEqual(square.strength, Halftone.strongest)
                    // The quote stops 104 points above the bottom, and the author is in the corner on the left.
                    if square.y < 142 || square.x < 140 { XCTAssertLessThan(square.strength, Halftone.behindWords + 0.02) }
                    if square.y < 60 { tops += 1 }
                    if square.y > 186 { bottoms += 1 }
                    strongest = max(strongest, square.strength)
                }
            }
            XCTAssertGreaterThan(tops, 1000, "The cloud never gets to the top")
            XCTAssertGreaterThan(bottoms, 1000)
            XCTAssertGreaterThan(strongest, 0.5)
        }
    }

    func testTheCloudIsFaintBehindALongAuthorToo() {
        for time in stride(from: 0.0, to: 120, by: 6) {
            for square in squares(seed: 345, time: time, wordsEnd: 298) where square.x < 298 {
                XCTAssertLessThan(square.strength, Halftone.behindWords + 0.02)
            }
        }
    }

    /// A picture stands still, so its one moment has to be a good one.
    func testThePictureHasAFullCorner() {
        for shape in PictureShape.allCases {
            for id in (0..<40).map({ _ in UUID() }) {
                let seed = Halftone.seed(for: id)
                let time = Halftone.fullestTime(width: PictureShape.width, height: shape.height, seed: seed, corner: shape.corner)
                var bright = 0, all = 0, above = 0.0
                Halftone.squares(
                    width: PictureShape.width, height: shape.height, time: time, seed: seed, wordsEnd: 158, corner: shape.corner
                ) { column, row, strength in
                    all += 1
                    if strength > 0.4 { bright += 1 }
                    if Double(row) * DotField.pitch + DotField.dot >= shape.corner { above = max(above, strength) }
                }
                XCTAssertGreaterThan(bright, 30, "\(shape), \(id)")
                XCTAssertGreaterThan(all, 500, "\(shape), \(id)")
                XCTAssertLessThanOrEqual(above, Halftone.behindWords)
            }
        }
    }
}
