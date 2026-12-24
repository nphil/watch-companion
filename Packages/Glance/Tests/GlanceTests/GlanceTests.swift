import Foundation
import ScreenData
import Testing
@testable import Glance

private let noon = 20_000.0 * 1440 + 720
private let us = Words(locale: Locale(identifier: "en_US"))
private let start = Date(timeIntervalSince1970: 1_800_000_000)

private func night(_ end: Double, score: Int? = 81) -> Glance.Night {
    .slept(.init(start: end - 440, end: end,
                 stages: [Stretch(.light, end - 440, end - 300.4), Stretch(.deep, end - 300.4, end - 200), Stretch(.awake, end - 200, end)],
                 asleep: 432, score: score))
}

private func glance(at minute: Double = noon) -> Glance {
    var glance = Glance()
    glance.heart = .init(72, at: minute)
    glance.energy = .init(64, at: minute)
    glance.steps = .init(6240, at: minute)
    glance.night = night(noon - 300)
    glance.battery = .init(percent: 49, daysLeft: 21, minute: minute)
    glance.written = start
    return glance
}

struct SnapshotTests {
    @Test func aRealDayFitsIntoTheKeychainAndComesBack() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let sample = try SampleWatch(.normal, day: 20_000, folder: folder)
        let made = try #require(try Glance(sample.pages, battery: .init(49, at: sample.now)))
        let data = try #require(made.data)
        #expect(data.count < 3000)
        let read = try #require(Glance(data))
        #expect(Glance.step(from: made, to: read, now: made.written) == .rest)
        #expect(read.bars == made.bars && read.energy == made.energy)
        // The bars end with the newest reading, and most of a normal day has one.
        let bars = try #require(made.bars), newest = try #require(made.energy).minute
        #expect((newest...newest + 20).contains(bars.start + Double(bars.indices.count) * Glance.Bars.length))
        #expect(bars.indices.compactMap { bars[$0] }.count > 40)
        #expect(sample.now - newest < Glance.fresh)
        guard case .slept(let night) = read.night else { Issue.record("no night"); return }
        #expect(night.stages.count > 5 && night.asleep > 300)
    }

    @Test func dataOfAnotherVersionIsNoReading() { #expect(Glance(Data("{\"heart\":3}".utf8)) == nil) }

    @Test func withoutEnergyTheHeartIsTheNumber() {
        var one = glance()
        #expect(one.main?.measure == .energy)
        #expect(one.others.map(\.measure) == [.heart, .steps])
        one.energy = nil
        #expect(one.main?.measure == .heart)
        #expect(one.others.map(\.measure) == [.steps])
    }
}

struct AgeTests {
    @Test func anOldReadingStandsWithATimeThatStaysTrue() {
        #expect(us.stamp(noon - 140, now: noon) == "9:40\u{202F}AM")
        #expect(us.stamp(noon - 1440, now: noon) == us.shortWeekday(19_999))
        #expect(us.stamp(noon - 14 * 1440, now: noon) == us.date(19_986))
    }

    /// iOS draws a widget ahead of time: there has to be a picture for the minute at which a reading grows old.
    @Test func thereIsAMomentForEveryReadingThatGrowsOld() {
        let one = glance()
        for kind in GlanceKind.allCases {
            let moments = one.moments(kind, from: noon)
            #expect(moments.first == noon && moments == moments.sorted() && Set(moments).count == moments.count)
        }
        #expect(one.moments(.heart, from: noon).contains { Glance.isOld(noon, at: $0) && $0 < noon + 32 })
        #expect(one.moments(.watch, from: noon).contains { one.isBatteryOld(at: $0) })
        #expect(one.moments(.sleep, from: noon).contains { one.isNightOld(at: $0) })
        #expect(!one.isNightOld(at: noon))
    }

    @Test func answersNeverCallAnOldValueNow() {
        let one = glance()
        func say(_ asked: AskedValue, _ now: Double) -> String? { one.answer(asked, now: now, us)?.text }
        #expect(say(.energy, noon) == "Energy is 64.")
        #expect(say(.energy, noon + 60) == "Energy was 64 at 12:00\u{202F}PM.")
        #expect(say(.heart, noon + 1440) == "Heart rate was 72 on \(us.weekday(20_000)).")
        #expect(say(.steps, noon) == "6,240 steps today.")
        #expect(say(.steps, noon + 60) == "6,240 steps by 12:00\u{202F}PM.")
        #expect(say(.steps, noon + 1440) == "6,240 steps on \(us.weekday(20_000)).")
        #expect(say(.sleep, noon) == "7 hours 12 minutes. Score 81.")
        #expect(say(.sleep, noon + 1440) == "7 hours 12 minutes in the night to \(us.weekday(20_000)). Score 81.")
        #expect(say(.battery, noon) == "49 percent, 21 days left.")
        #expect(one.answer(.sleep, now: noon, us)?.value == 432)
        #expect(Glance().answer(.heart, now: noon, us) == nil)
    }
}

struct ReloadTests {
    @Test func smallStepsWaitUntilTheyAddUp() {
        let shown = glance()
        var new = shown
        new.heart = .init(76, at: noon + 5)
        #expect(Glance.step(from: shown, to: new, now: start + 300) == .rest)
        new.heart = .init(76, at: noon + 28)
        #expect(Glance.step(from: shown, to: new, now: start + 1700) == .show([.heart, .today]))
        #expect(Glance.step(from: nil, to: new, now: start) == .show(Set(GlanceKind.allCases)))
    }

    @Test func atMostOnceInAQuarterOfAnHourButForTheNight() {
        let shown = glance()
        var new = shown
        new.battery?.percent = 48
        #expect(Glance.step(from: shown, to: new, now: start + 60) == .wait(until: start + 900))
        #expect(Glance.step(from: shown, to: new, now: start + 900) == .show([.watch]))
        // The phone's clock was set back.
        #expect(Glance.step(from: shown, to: new, now: start - 3600) == .show([.watch]))
        new.night = night(noon - 10)
        #expect(Glance.step(from: shown, to: new, now: start + 60) == .show([.watch, .sleep, .today]))
    }
}

struct TransferTests {
    private let map = Transfer(.map, id: "map", name: "Trail map"), app = Transfer(.app, id: "7", name: "Compass")

    @Test func onlyALongOneIsShown() {
        var plan = TransferPlan()
        #expect(plan.take([(app, .moving(0))], now: start, canStart: true) == nil)
        #expect(plan.take([(app, .moving(0.3))], now: start + 4, canStart: true) == nil)  // done in ten seconds
        #expect(plan.take([(app, .done)], now: start + 12, canStart: true) == nil)

        #expect(plan.take([(map, .moving(0))], now: start + 20, canStart: true) == nil)
        #expect(plan.take([(map, .moving(0.02))], now: start + 24, canStart: true)
            == .start(map, TransferState(.moving, share: 0.02, minutesLeft: 4)))
        #expect(plan.take([(map, .moving(0.03))], now: start + 25, canStart: true) == nil)
        #expect(plan.take([(map, .moving(0.5))], now: start + 124, canStart: false)
            == .update(TransferState(.moving, share: 0.5, minutesLeft: 2)))
        #expect(plan.take([(map, .waiting)], now: start + 125, canStart: false) == .update(TransferState(.waiting, share: 0.5)))
        #expect(plan.take([(map, .waiting)], now: start + 190, canStart: false) == nil)
        #expect(plan.take([(map, .done)], now: start + 200, canStart: false) == .end(TransferState(.done, share: 1)))
        #expect(!plan.isShowing)
    }

    @Test func onlyWhileTheAppIsInFront() {
        var plan = TransferPlan()
        for i in 0...10 {
            #expect(plan.take([(map, .moving(Double(i) / 200))], now: start + Double(i), canStart: false) == nil)
        }
        #expect(plan.take([(map, .moving(0.06))], now: start + 11, canStart: true) != nil)
    }

    @Test func leavingEarlyShowsItToo() {
        var plan = TransferPlan()
        #expect(plan.take([(map, .moving(0.01))], now: start, canStart: true, leaves: true)
            == .start(map, TransferState(.moving, share: 0.01)))
        // Stopped by the person: it goes without a word.
        #expect(plan.take([], now: start + 5, canStart: false) == .end(nil))
    }

    /// iOS often ends the app during a long map, and starts it again.
    @Test func oneFromBeforeGoesOn() {
        var plan = TransferPlan()
        plan.resume(map, TransferState(.moving, share: 0.4), now: start)
        #expect(plan.take([], now: start + 1, canStart: false) == nil)
        #expect(plan.take([(map, .waiting)], now: start + 5, canStart: false) == .update(TransferState(.waiting, share: 0.4)))
        plan.resume(map, TransferState(.moving, share: 0.4), now: start)
        #expect(plan.take([], now: start + 21, canStart: false) == .end(nil))
    }

    @Test func theNextOneFollows() {
        var plan = TransferPlan()
        _ = plan.take([(app, .moving(0.1))], now: start, canStart: true, leaves: true)
        #expect(plan.take([(app, .failed), (map, .moving(0))], now: start + 60, canStart: true)
            == .end(TransferState(.failed, share: 0.1)))
        #expect(plan.take([(map, .moving(0.01))], now: start + 70, canStart: true)
            == .start(map, TransferState(.moving, share: 0.01, minutesLeft: 17)))
    }
}
