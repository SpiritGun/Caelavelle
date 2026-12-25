import XCTest
@testable import Caelavelle

final class JourneyTests: XCTestCase {
    private let screens = [CGSize(width: 375, height: 667), CGSize(width: 402, height: 874), CGSize(width: 440, height: 956)]
    private let cues: [Picture: CGSize] = [.inhale: CGSize(width: 563, height: 148), .exhale: CGSize(width: 563, height: 148)]

    private func scene(_ size: CGSize = CGSize(width: 402, height: 874), reduceMotion: Bool = false) -> NightScene {
        NightScene(size: size, reduceMotion: reduceMotion, cueSizes: cues)
    }

    func testCountdownValuesAndPauses() {
        for (time, value) in [(0.0, 10), (3.99, 10), (4.5, 9), (8.49, 9), (22.5, 5), (40.5, 1), (44.49, 1)] {
            XCTAssertEqual(Journey.numeral(at: time)?.value, value, "\(time)")
        }
        for time in [-0.1, 4, 4.49, 44.5, 45] { XCTAssertNil(Journey.numeral(at: time), "\(time)") }
        XCTAssertTrue(scene().journey(at: 4.2).isEmpty, "Nothing between two numbers")
        XCTAssertTrue(scene().journey(at: 45.5).contains { $0.ink == .number(0) }, "Zero recedes after one")
        XCTAssertFalse(scene().journey(at: 47).contains { $0.ink == .number(0) })
    }

    func testNumbersNeverRush() {
        for step in 0..<400 {
            let now = Journey.numeralScale(at: Double(step) / 400), next = Journey.numeralScale(at: Double(step + 1) / 400)
            let growth = (next / now - 1) / (Journey.numeralTravels / 400)
            XCTAssertGreaterThan(growth, 0)
            XCTAssertLessThan(growth, 0.5, "At most half its size again each second")
        }
    }

    func testTwoGuidedBreathsThenNoMoreWords() {
        for (time, isInhale) in [(0.0, true), (5.9, true), (6, false), (13.9, false), (18, true), (24, false), (31.9, false)] {
            XCTAssertEqual(Breath.state(at: time).cue?.isInhale, isInhale, "\(time)")
        }
        for time in [14.0, 17.9, 32, 40, 300] { XCTAssertNil(Breath.state(at: time).cue, "\(time)") }
        XCTAssertEqual(Breath.state(at: 3).level, 0.5, accuracy: 1e-9)
        XCTAssertEqual(Breath.state(at: 6).level, 1)
        XCTAssertEqual(Breath.state(at: 16).level, 0)
        XCTAssertEqual(Breath.state(at: 38).level, 1, "Breathing goes on without words")
    }

    func testPhrasesThenRingThenSleeper() {
        XCTAssertFalse(scene().journey(at: 48.9).contains { $0.ink == .phraseGrains })
        XCTAssertTrue(scene().journey(at: 65).contains { $0.ink == .phraseGrains })
        XCTAssertFalse(scene().journey(at: 85).contains { $0.ink == .phraseGrains })
        XCTAssertTrue(scene().journey(at: 88).contains { $0.ink == .sweptPicture(.cloudA) })
        XCTAssertFalse(scene().journey(at: 88).contains { $0.ink == .arrivalGrains })
        XCTAssertTrue(scene().journey(at: 93).contains { $0.ink == .arrivalGrains })
        XCTAssertTrue(scene().journey(at: 99).contains { $0.ink == .picture(.quilt) })
        XCTAssertTrue(scene().rescue(at: 31, shade: 0.5).contains { $0.ink == .picture(.quilt) })
    }

    func testTheLampOutlivesTheSleeperAndNeverMoves() {
        for world in World.allCases {
            var scene = scene()
            scene.world = world
            func lamp(_ visibility: Farewell.Visibility) -> Sprite? {
                scene.journey(at: 155, visibility: visibility).first { $0.ink == .brightPicture(.lamp) }?.sprites.first
            }
            let gone = Farewell.Visibility(body: 0, ringRelease: 1, bodyRelease: 1)
            XCTAssertEqual(lamp(.init()), lamp(gone), world.name)
            XCTAssertFalse(scene.journey(at: 155, visibility: gone).contains { $0.ink == .picture(.zed) })
            let black = Farewell.Visibility(body: 0, lamp: 0, ringRelease: 1, bodyRelease: 1)
            XCTAssertTrue(scene.journey(at: 155, visibility: black).allSatisfy { $0.ink == .fill })
        }
    }

    func testWorldsNeverRepeatImmediately() {
        for last in World.allCases {
            for _ in 0..<60 { XCTAssertNotEqual(World.random(after: last), last) }
        }
    }

    func testReduceMotionKeepsDigitsStill() {
        let early = scene(reduceMotion: true).journey(at: 0.5).first?.motion.size
        let late = scene(reduceMotion: true).journey(at: 3.5).first?.motion.size
        XCTAssertEqual(early, late)
    }

    func testBlanketRisesFromAFixedLowerEdge() {
        func quilt(at time: TimeInterval) -> Sprite? {
            scene().journey(at: time).first { $0.ink == .picture(.quilt) }?.sprites.first
        }
        guard let low = quilt(at: 98), let high = quilt(at: 104) else { return XCTFail("No quilt") }
        XCTAssertGreaterThan(high.axisY.y, low.axisY.y * 1.09)
    }

    func testEverySpriteIsFiniteAndNothingOverflowsOpacity() {
        for size in screens {
            for reduceMotion in [false, true] {
                let scene = scene(size, reduceMotion: reduceMotion)
                for step in 0...520 {
                    let time = Double(step) * 0.3
                    var strokes = scene.journey(at: time, visibility: Farewell(stage: .releasing, since: 130).visibility(at: time))
                    strokes += scene.rescue(at: time, shade: 0.5)
                    if time <= 9 {
                        strokes += scene.trail(from: CGPoint(x: 100, y: 200), serial: step, age: time)
                        let orb = Orb.place(home: CGPoint(x: 200, y: 600), glow: 0.3, dissolve: time, in: size, reduceMotion: reduceMotion)
                        strokes += scene.dissolve(at: time, orb: orb)
                    }
                    for sprite in strokes.flatMap(\.sprites) {
                        let values = [sprite.center.x, sprite.center.y, sprite.axisX.x, sprite.axisY.y, sprite.alpha]
                        XCTAssertTrue(values.allSatisfy(\.isFinite), "\(time)")
                        XCTAssertTrue((0...1.0001).contains(sprite.alpha), "\(sprite.alpha) at \(time)")
                    }
                }
            }
        }
    }

    func testThoughtsStayOnScreenWhileTheyWander() {
        for size in screens {
            for _ in 0..<20 {
                var layout = ThoughtLayout()
                let floor = Double(size.height) - 210
                layout.fit(size: size, floor: floor, at: 0)
                for slot in layout.slots.indices {
                    let thought = Thought(id: UUID(), label: "", slot: slot, appearedAt: 0, isCustom: true)
                    for step in 0..<100 {
                        let star = layout.star(of: thought, at: Double(step) * 0.2, reduceMotion: false)
                        let halfWidth = size.width * 0.42 / 2
                        XCTAssertGreaterThan(star.x - halfWidth, 0)
                        XCTAssertLessThan(star.x + halfWidth, size.width)
                        XCTAssertGreaterThan(star.y, 68)
                        XCTAssertLessThan(star.y + 40, floor + 12)
                    }
                }
                let first = layout.slots.prefix(3)
                XCTAssertEqual(Set(first.map { Int($0.row) }).count, 3, "One star to a row")
            }
        }
    }

    func testStarsMoveSmoothlyWhenTheKeyboardRises() {
        var layout = ThoughtLayout()
        layout.fit(size: screens[1], floor: 660, at: 0)
        let thought = Thought(id: UUID(), label: "", slot: 2, appearedAt: 0, isCustom: false)
        let before = layout.star(of: thought, at: 5, reduceMotion: true)
        layout.fit(size: screens[1], floor: 380, at: 5)
        XCTAssertEqual(layout.star(of: thought, at: 5, reduceMotion: true).y, before.y, accuracy: 1e-6)
        XCTAssertLessThan(layout.star(of: thought, at: 6, reduceMotion: true).y, 380)
    }

    // MARK: The empty sky

    func testTheTenTakesOverWhereTheOrbLeavesIt() throws {
        for reduceMotion in [false, true] {
            let scene = scene(reduceMotion: reduceMotion)
            let orb = Orb.place(home: CGPoint(x: 201, y: 750), glow: 0.5, dissolve: Dissolve.ends, in: scene.size, reduceMotion: reduceMotion)
            XCTAssertEqual(orb.center.y, scene.size.height / 2, accuracy: 1e-6)
            XCTAssertEqual(orb.opacity, 0, accuracy: 1e-6)
            let last = try XCTUnwrap(scene.dissolve(at: Dissolve.ends, orb: orb).first { $0.ink == .dissolvingNumber }).motion
            let next = try XCTUnwrap(scene.journey(at: Dissolve.handoff).first { $0.ink == .number(10) }).motion
            XCTAssertEqual(last.size, next.size, accuracy: 1e-4)
            XCTAssertEqual(last.progress, next.progress, accuracy: 1e-6)
            XCTAssertEqual(last.alpha, next.alpha, accuracy: 1e-6)
        }
    }

    func testTheWordsAreGoneBeforeTheOrbRises() {
        XCTAssertEqual(Dissolve.caption(quiet: 0, age: -8).opacity, 0)
        XCTAssertEqual(Dissolve.caption(quiet: 2, age: -6).opacity, 1)
        XCTAssertEqual(Dissolve.caption(quiet: 8, age: -0.01).opacity, 0, accuracy: 1e-9)
        XCTAssertEqual(Dissolve.caption(quiet: 8, age: 0).opacity, 0)
        XCTAssertEqual(Dissolve.caption(quiet: 9, age: 0.6).opacity, 1)
        XCTAssertEqual(Dissolve.caption(quiet: 9, age: Dissolve.lifts).opacity, 0)
    }

    // MARK: Nightly thoughts

    func testEveryNightDealsThreeNewThoughts() {
        XCTAssertEqual(Set(Nightly.thoughts).count, 220)
        XCTAssertTrue(Nightly.thoughts.allSatisfy { !$0.isEmpty && $0.count <= Thought.limit })
        var nightly = Nightly(), random = SystemRandomNumberGenerator(), seen: [String] = [], last: [String] = []
        for night in 0..<73 {
            let hand = nightly.deal(for: "\(night)", using: &random)
            XCTAssertEqual(Set(hand).count, 3)
            XCTAssertTrue(Set(hand).isDisjoint(with: last))
            XCTAssertEqual(nightly.deal(for: "\(night)", using: &random), hand, "The same thoughts all night")
            if night < 40 {
                XCTAssertEqual(hand.filter { $0.hasSuffix("?") }.count, 1)
                XCTAssertEqual(hand.filter { !$0.hasSuffix("?") && !$0.contains(" ") }.count, 1)
            }
            seen += hand
            last = hand
        }
        XCTAssertEqual(Set(seen).count, 219, "Nothing comes back before the whole list has been seen")
    }

    func testANightLastsUntilFive() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Kolkata"))
        func night(_ text: String) -> String {
            Nightly.night(of: ISO8601DateFormatter().date(from: text) ?? .distantPast, calendar: calendar)
        }
        XCTAssertEqual(night("2026-12-24T23:00:00+05:30"), night("2026-12-25T04:59:00+05:30"))
        XCTAssertNotEqual(night("2026-12-25T04:59:00+05:30"), night("2026-12-25T05:01:00+05:30"))
    }

    // MARK: Artwork

    func testStardustIsTheSameEveryNight() {
        let first = Stardust(), second = Stardust()
        XCTAssertEqual(first.bed.specks, second.bed.specks)
        XCTAssertEqual(first.zed.specks.count, 1050)
        XCTAssertEqual(first.quilt.specks.count, 20_050)
        XCTAssertGreaterThanOrEqual(first.clouds[0].specks.count, 16_500)
        XCTAssertEqual(first.loose[0].count, 4125)
    }

    func testEveryWorldAndNumberIsDrawn() {
        for world in World.allCases where world != .cozyBed {
            XCTAssertGreaterThan(WorldDust.scenery(of: world)?.specks.count ?? 0, 8000, world.name)
        }
        XCTAssertNil(WorldDust.scenery(of: .cozyBed))
        XCTAssertGreaterThan(WorldDust.sleeper().specks.count, 1000)
        XCTAssertGreaterThan(WorldDust.blanket().specks.count, 1000)
        for number in 0...10 { XCTAssertGreaterThan(NumberCloud.grains(for: number).count, 300, "\(number)") }
    }

    func testPhrasesFillTheirLetters() {
        var page = [UInt8](repeating: 0, count: PhraseCloud.width * PhraseCloud.height)
        for y in 100..<200 { for x in 400..<800 { page[y * PhraseCloud.width + x] = 255 } }
        let grains = PhraseCloud.grains(coverage: [page, page, page], span: 400)
        XCTAssertEqual(grains.count, PhraseCloud.count)
        XCTAssertTrue(grains.allSatisfy { abs($0.a.x) < 0.51 && abs($0.a.y) < 0.14 })
    }

    // MARK: Sound

    func testThereAreEighteenSoundsAndEachIsKnown() {
        XCTAssertEqual(Sound.all.count, 18)
        XCTAssertEqual(Set(Sound.all.map(\.file)).count, 18)
        XCTAssertEqual(Sound.Group.allCases.map { group in Sound.all.filter { $0.group == group }.count }, [5, 8, 5])
        XCTAssertEqual(Sound.landing.id, "veil")
        XCTAssertEqual(Sound.defaultJourney.id, "safe")
    }

    #if os(iOS)
    func testEverySoundIsInTheApp() {
        for sound in Sound.all { XCTAssertNotNil(Bundle.main.url(forResource: sound.file, withExtension: sound.type), sound.file) }
    }
    #endif

    func testTimerFadesOverItsLastTwelveSeconds() {
        let envelope = SoundEnvelope.playing(from: 0, fadeIn: 2, minutes: 15)
        XCTAssertEqual(envelope.level(at: 1), 0.5, accuracy: 1e-9)
        XCTAssertEqual(envelope.level(at: 888), 1, accuracy: 1e-9)
        XCTAssertEqual(envelope.level(at: 894), 0.5, accuracy: 1e-9)
        XCTAssertEqual(envelope.level(at: 900), 0)
        XCTAssertEqual(SoundEnvelope.playing(from: 0, fadeIn: 2, minutes: nil).level(at: 90_000), 1)
    }

    func testStoppingFadesFromTheCurrentLevelAndNeverExtendsATimer() {
        let playing = SoundEnvelope.playing(from: 0, fadeIn: 2, minutes: 15)
        let stopping = playing.stopping(at: 1, over: 2)
        XCTAssertEqual(stopping.level(at: 1), 0.5, accuracy: 1e-9)
        XCTAssertEqual(stopping.level(at: 2), 0.25, accuracy: 1e-9)
        XCTAssertEqual(stopping.level(at: 3), 0)
        XCTAssertEqual(playing.stopping(at: 899, over: 5).endsAt, 900)
    }
}
