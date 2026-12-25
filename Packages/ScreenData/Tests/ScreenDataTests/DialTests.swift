import Foundation
import Testing
@testable import ScreenData

struct DialTests {
    private let clock = Dial(isWheel: false, bars: 144), wheel = Dial(isWheel: true, bars: 144)
    /// 4:12 PM on some day.
    private let shown = 20_000.0 * 1440 + 972

    @Test(arguments: [false, true], [72, 144])
    func nothingStandsInTheFuture(isWheel: Bool, bars: Int) {
        let dial = Dial(isWheel: isWheel, bars: bars)
        for minute in stride(from: shown, to: shown + 1440, by: 7.3) {
            var starts: Set<Double> = []
            for index in 0..<bars {
                guard let bar = dial.bar(index, shown: minute) else { continue }
                #expect(bar.start <= minute + 0.001 && bar.start > minute - dial.reach - dial.step)
                #expect(bar.strength > 0 && bar.strength <= 1 && bar.growth > 0 && bar.growth <= 1)
                starts.insert(bar.start)
            }
            // Every stretch once, all but the gap.
            #expect(abs(Double(starts.count) * dial.step - dial.reach) <= dial.step)
        }
    }

    @Test func everyBarStandsAtItsOwnPlace() {
        for dial in [clock, wheel] {
            for index in 0..<dial.bars {
                guard let bar = dial.bar(index, shown: shown) else { continue }
                let angle = dial.angle(of: bar.start + dial.step / 2, shown: shown)
                #expect(abs(dial.moment(at: angle, shown: shown) - (bar.start + dial.step / 2)) < 1e-6 || bar.start + dial.step / 2 > shown)
            }
        }
    }

    @Test func isARealClock() {
        let nine = 20_000.0 * 1440 + 540
        #expect(abs(clock.angle(of: nine, shown: shown) - 1.5 * .pi) < 1e-9)
        #expect(abs(clock.angle(of: nine + 720, shown: shown) - 1.5 * .pi) < 1e-9)
        // A touch on nine o'clock means this morning, one just after the hand nothing.
        #expect(clock.moment(at: 1.5 * .pi, shown: shown) == nine)
        #expect(clock.moment(at: clock.angle(of: shown + 30, shown: shown), shown: shown) == shown)
        #expect(clock.minutes(turned: 2 * .pi) == 720 && wheel.minutes(turned: 2 * .pi) == -1440)
        #expect(wheel.angle(of: shown, shown: shown) == 0)
    }

    @Test func theOlderThePaler() throws {
        let bars = (0..<144).compactMap { clock.bar($0, shown: shown) }.sorted { $0.start < $1.start }
        let newest = try #require(bars.last), oldest = try #require(bars.first)
        #expect(newest.strength == 1 && oldest.strength < 0.35)
        #expect(zip(bars, bars.dropFirst()).allSatisfy { $0.strength <= $1.strength + 1e-9 })
    }

    @Test func aNightEndsAtTheHandAndAtTheGap() {
        #expect(clock.visible(from: shown - 60, to: shown + 60, shown: shown, cap: 2) == shown - 58...shown - 2)
        #expect(clock.visible(from: shown - 2000, to: shown - 300, shown: shown, cap: 0) == shown - 660...shown - 300)
        #expect(clock.visible(from: shown - 1000, to: shown - 700, shown: shown, cap: 2) == nil)
        #expect(clock.visible(from: shown + 1, to: shown + 100, shown: shown, cap: 2) == nil)
    }

    @Test(arguments: [(320.0, 568.0), (375, 667), (375, 812), (390, 844), (402, 874), (440, 956)])
    func theWindowIsClearOfTheClock(width: Double, height: Double) {
        let place = ClockPlace(width: width, height: height, top: 50)
        let far = hypot(place.windowX - place.x, place.windowY - place.y)
        #expect(far >= place.size / 2 + place.window + 7.9)
        #expect(place.windowX + place.window <= width - 15.9 && place.windowY - place.window >= 57.9)
        #expect(place.x - place.size / 2 >= 27 && place.size > 200)
    }
}
