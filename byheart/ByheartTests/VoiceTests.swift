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

    // MARK: Halftone

    func testTheCloudStaysClearOfTheWords() {
        for id in (0..<50).map({ _ in UUID() }) {
            let seed = Halftone.seed(for: id)
            XCTAssertEqual(seed, Halftone.seed(for: id))
            var shown = 0
            for x in stride(from: 3.0, to: 370, by: Halftone.step) {
                for y in stride(from: 3.0, to: 108, by: Halftone.step) {
                    guard let radius = Halftone.radius(x: x, y: y, width: 370, height: 108, time: 12, seed: seed) else { continue }
                    shown += 1
                    XCTAssertGreaterThan(x, 370 * 0.26)
                    XCTAssertLessThanOrEqual(radius, Halftone.step * 0.6)
                    if y < 10 { XCTAssertLessThan(radius, 1) }
                }
            }
            XCTAssertGreaterThan(shown, 150, "Too little to see")

            let credit = CGRect(x: 16, y: 56, width: 150, height: 36)
            for x in stride(from: credit.minX - 6, through: credit.maxX + 6, by: 3) {
                for y in stride(from: credit.minY, through: credit.maxY, by: 3) {
                    XCTAssertNil(Halftone.radius(x: x, y: y, width: 370, height: 108, time: 12, seed: seed, words: credit))
                }
            }
        }
    }
}
