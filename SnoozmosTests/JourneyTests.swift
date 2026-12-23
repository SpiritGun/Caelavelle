import XCTest
@testable import Snoozmos

final class JourneyTests: XCTestCase {
    private let screens = [CGSize(width: 375, height: 667), CGSize(width: 402, height: 874), CGSize(width: 440, height: 956)]
    private let cues: [Picture: CGSize] = [.inhale: CGSize(width: 563, height: 148), .exhale: CGSize(width: 563, height: 148)]

    private func scene(_ size: CGSize = CGSize(width: 402, height: 874), reduceMotion: Bool = false) -> NightScene {
        NightScene(size: size, reduceMotion: reduceMotion, cueSizes: cues)
    }

    func testCountdownValues() {
        for (time, value) in [(0.0, 10), (2.99, 10), (3, 9), (15, 5), (27, 1), (29.99, 1)] {
            XCTAssertEqual(Journey.numeral(at: time)?.value, value, "\(time)")
        }
        XCTAssertNil(Journey.numeral(at: 30))
        XCTAssertNil(Journey.numeral(at: -0.1))
        XCTAssertTrue(scene().journey(at: 30.5).contains { $0.ink == .numeral }, "Zero recedes after one")
        XCTAssertFalse(scene().journey(at: 32).contains { $0.ink == .numeral })
    }

    func testCueWordsAtEachBoundary() {
        for (time, isInhale) in [(48.0, true), (50, true), (52, false), (55, false), (60, true), (65, false)] {
            XCTAssertEqual(Journey.cue(at: time)?.isInhale, isInhale, "\(time)")
        }
        for time in [47.9, 68, 81, 86, 145] { XCTAssertNil(Journey.cue(at: time), "\(time)") }
    }

    func testBreathFollowsFourInSixOut() {
        XCTAssertEqual(Breath.level(at: 0), 0)
        XCTAssertEqual(Breath.level(at: 2), 0.5, accuracy: 1e-9)
        XCTAssertEqual(Breath.level(at: 4), 1)
        XCTAssertEqual(Breath.level(at: 7), 0.5, accuracy: 1e-9)
        XCTAssertEqual(Breath.level(at: 10), 0)
        XCTAssertEqual(Breath.level(at: -5), 0)
    }

    func testDigitsTravelStraightThroughTheCenter() {
        for size in screens {
            var last: Float = 0
            for step in 0..<30 {
                guard let digit = scene(size).journey(at: 6 + Double(step) * 0.1).first?.sprites.first else { return XCTFail("No digit") }
                XCTAssertEqual(digit.center.x, Float(size.width / 2), accuracy: 0.01)
                XCTAssertEqual(digit.center.y, Float(size.height / 2), accuracy: 0.01)
                XCTAssertGreaterThan(digit.axisX.x, last)
                last = digit.axisX.x
            }
        }
    }

    func testReduceMotionKeepsDigitsStill() {
        let early = scene(reduceMotion: true).journey(at: 0.5).first?.sprites.first?.axisX
        let late = scene(reduceMotion: true).journey(at: 2.5).first?.sprites.first?.axisX
        XCTAssertEqual(early, late)
    }

    func testBlanketRisesFromAFixedLowerEdge() {
        func quilt(at time: TimeInterval) -> Sprite? {
            scene().journey(at: time).first { $0.ink == .picture(.quilt) }?.sprites.first
        }
        guard let low = quilt(at: 68), let high = quilt(at: 72) else { return XCTFail("No quilt") }
        XCTAssertGreaterThan(high.axisY.y, low.axisY.y * 1.09)
    }

    func testEverySpriteIsFiniteAndNothingOverflowsOpacity() {
        for size in screens {
            for reduceMotion in [false, true] {
                let scene = scene(size, reduceMotion: reduceMotion)
                for step in 0...1700 {
                    let time = Double(step) * 0.1
                    var strokes = scene.journey(at: time)
                    if time <= 90 { strokes += scene.rescue(at: time, shade: 0.5) }
                    if time <= 3.3 { strokes += scene.trail(from: CGPoint(x: 100, y: 200), age: time) }
                    for sprite in strokes.flatMap(\.sprites) {
                        let values = [sprite.center.x, sprite.center.y, sprite.axisX.x, sprite.axisY.y, sprite.alpha]
                        XCTAssertTrue(values.allSatisfy(\.isFinite), "\(time)")
                        XCTAssertTrue((0...1.0001).contains(sprite.alpha), "\(sprite.alpha) at \(time)")
                    }
                }
            }
        }
    }

    func testTheNightEndsInFullBlack() {
        let last = scene().journey(at: Journey.ends).last
        XCTAssertEqual(last?.ink, .fill)
        XCTAssertEqual(last?.sprites.first?.alpha, 1)
    }

    func testThoughtsStayOnScreenWhileTheyWander() {
        for size in screens {
            for slot in ThoughtLayout.slots.indices {
                for step in 0..<200 {
                    let point = ThoughtLayout.center(slot: slot, appearedAt: 0, isCustom: true, at: Double(step) * 0.2,
                                                     in: size, reduceMotion: false)
                    let halfWidth = size.width * 0.39 / 2
                    XCTAssertGreaterThan(point.x - halfWidth, 0)
                    XCTAssertLessThan(point.x + halfWidth, size.width)
                }
            }
        }
    }

    // MARK: Artwork

    func testStardustIsTheSameEveryNight() {
        let first = Stardust(), second = Stardust()
        XCTAssertEqual(first.bed.specks, second.bed.specks)
        XCTAssertEqual(first.zed.specks.count, 1050)
        XCTAssertEqual(first.quilt.specks.count, 20_050)
        XCTAssertGreaterThanOrEqual(first.clouds[0].specks.count, 16_500)
    }

    func testNumeralStrokesStayInsideTheirSquare() {
        XCTAssertEqual(Numerals.segments.count, 10)
        for strokes in Numerals.segments {
            XCTAssertFalse(strokes.isEmpty)
            for segment in strokes {
                for value in [segment.x, segment.y, segment.z, segment.w] { XCTAssertLessThan(abs(value), 60) }
            }
        }
    }

    // MARK: Sound

    func testSoundFadesInHoldsAndEndsOnTime() {
        let envelope = SoundEnvelope(startsAt: 0, endsAt: 600)
        XCTAssertEqual(envelope.level(at: 0), 0)
        XCTAssertEqual(envelope.level(at: 1.3), 0.325, accuracy: 1e-9)
        XCTAssertEqual(envelope.level(at: 300), 0.65)
        XCTAssertEqual(envelope.level(at: 595), 0.325, accuracy: 1e-9)
        XCTAssertEqual(envelope.level(at: 600), 0)
        XCTAssertEqual(envelope.level(at: 9000), 0)
    }

    func testStoppingFadesFromTheCurrentLevel() {
        let stopping = SoundEnvelope(startsAt: 0, endsAt: 600).stopping(at: 1.3)
        XCTAssertEqual(stopping.level(at: 1.3), 0.325, accuracy: 1e-9)
        XCTAssertEqual(stopping.level(at: 3.8), 0, accuracy: 1e-9)
    }

    func testMusicBreathesWithTheBlanket() {
        XCTAssertEqual(BreathTone.journey(at: 0), .open)
        XCTAssertEqual(BreathTone.journey(at: 58).gain, 0.5, accuracy: 1e-9)
        XCTAssertEqual(BreathTone.journey(at: 58).cutoff, 390, accuracy: 1e-6)
        XCTAssertEqual(BreathTone.journey(at: 62).gain, 1, accuracy: 1e-9)
        XCTAssertEqual(BreathTone.journey(at: 62).cutoff, 1850, accuracy: 1e-6)
        XCTAssertEqual(BreathTone.journey(at: 400).gain, 0.6, accuracy: 1e-9)
    }
}
