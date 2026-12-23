import Foundation
import Testing
@testable import GarminFiles
import WatchData

struct NightAndTrainingTests {
    static func date(_ seconds: Int) -> Date { MonitoringTests.date(seconds) }

    @Test func readsANight() throws {
        var file = writer(type: 49)
        file.message(21, [.time(testTime), .code(0, 74), .code(1, 0)], local: 1)
        // Each level message ends a stage.
        for (minutes, level) in [(10, 1), (40, 2), (60, 2), (90, 3), (120, 4)] {
            file.message(275, [.time(testTime + minutes * 60), .code(0, level)], local: 2)
        }
        file.message(21, [.time(testTime + 7200), .code(0, 74), .code(1, 1)], local: 1)
        file.message(346, [.u8(6, 82), .u8(7, 80), .u8(3, 70), .u8(11, 2), .u16(15, 1550)], local: 3)
        file.message(382, [.time(testTime + 7200), .u16(1, 14)], local: 4)
        file.message(412, [.u32(0, testTime + 40_000), .u32(2, testTime + 41_200), .code(5, 0)], local: 5)
        file.message(297, [.time(testTime + 600), .i16(0, 1300)], local: 6)
        file.message(297, [.time(testTime + 660), .i16(0, 1500)], local: 6)
        let watch = try GarminFile(file.file())
        let sleep = try #require(watch.sleep)
        #expect(watch.kind == .sleep)
        #expect(sleep.start == Self.date(testTime) && sleep.end == Self.date(testTime + 7200))
        #expect(sleep.stages.map(\.level) == [.awake, .light, .deep, .rem])
        #expect(sleep.duration(of: .light) == 50 * 60)
        #expect(sleep.stages.first?.start == sleep.start)
        #expect(sleep.score?.overall == 82 && sleep.score?.quality == 80 && sleep.score?.deep == 70)
        #expect(sleep.awakenings == 2 && sleep.averageStress == 15.5 && sleep.restlessMoments == 14)
        #expect(sleep.naps.map(\.isDeleted) == [false])
        #expect(sleep.averages(of: try #require(watch.monitoring))?.breathing == 14)
    }

    @Test func readsHeartRateVariability() throws {
        var file = writer(type: 68)
        file.message(371, [.time(testTime), .u16(0, 48 * 128)], local: 1)
        file.message(371, [.time(testTime + 300), .u16(0, nil)], local: 1)
        file.message(370, [.time(testTime + 600), .u16(0, 46 * 128), .u16(1, 47 * 128 + 64), .u16(2, 70 * 128),
                           .u16(3, 30 * 128), .u16(4, 40 * 128), .u16(5, 55 * 128), .code(6, 4)], local: 2)
        let watch = try GarminFile(file.file())
        let variability = try #require(watch.heartRateVariability)
        #expect(watch.kind == .heartRateVariability)
        #expect(variability.values == [Sample(time: Self.date(testTime), value: 48)])
        #expect(variability.summary?.lastNightAverage == 47.5 && variability.summary?.weeklyAverage == 46)
        #expect(variability.summary?.baselineBalancedUpper == 55 && variability.summary?.status == .balanced)
        #expect(watch.metrics == nil)
    }

    @Test func readsTrainingValues() throws {
        var file = writer(type: 44)
        file.message(241, [.time(testTime), .u32(0, testTime - 18_000)], local: 1)
        file.message(229, [.u32(0, testTime), .u16(2, 485), .u8(3, 33), .code(5, 1)], local: 2)
        file.message(369, [.time(testTime), .u8(0, 64), .code(1, 3), .u8(4, 80), .u16(7, 600)], local: 3)
        file.message(232, [.time(testTime), .code(2, 4), .u16(5, 420)], local: 4)
        file.message(378, [.time(testTime), .u16(3, 300), .u16(4, 280), .u8(5, 11)], local: 5)
        file.message(284, [.u32(1, testTime), .u16(0, 720)], local: 6)
        file.message(339, [.time(testTime), .u16(1, 1500), .u16(2, 3100), .u16(3, 6900), .u32(4, 14_400)], local: 7)
        file.message(403, [.time(testTime), .u16(0, 5100), .code(1, 2)], local: 8)
        file.message(402, [.time(testTime), .u16(0, 40), .u16(1, 30), .u16(2, 50)], local: 9)
        file.message(281, [.time(testTime), .u16(4, 0), .u16(11, 295)], local: 10)
        file.message(410, [.time(testTime), .u16(0, 480), .u16(1, 500)], local: 11)
        file.message(356, [.time(testTime), .u16(4, nil), .u8(8, 170)], local: 12)
        file.message(140, [.time(testTime), .u32(7, Int(52.5 / 3.5 * 65536))], local: 13)
        let watch = try GarminFile(file.file())
        let metrics = try #require(watch.metrics)
        #expect(watch.utcOffset == -18_000)
        #expect(metrics.vo2Max.map(\.value) == [48.5, 52.5])
        #expect(metrics.vo2Max.first?.fitnessAge == 33)
        #expect(metrics.readiness.first?.score == 64 && metrics.readiness.first?.recoveryTime == 600)
        #expect(metrics.status.first?.status == 4 && metrics.status.first?.weeklyLoad == 420)
        #expect(metrics.load.first?.acute == 300 && metrics.load.first?.acuteChronicRatio == 1.1)
        #expect(metrics.recovery == [RecoveryTime(start: Self.date(testTime), minutes: 720)])
        #expect(metrics.racePredictions.first?.marathon == 14_400)
        #expect(metrics.endurance.first?.score == 5100 && metrics.hill.first?.endurance == 50)
        #expect(metrics.acclimatization.first?.altitude == 295)
        #expect(metrics.sleepNeed.first?.tonightMinutes == 500)
        #expect(metrics.thresholds.first?.runningHeartRate == 170)
    }

    @Test func readsAnActivity() throws {
        var file = writer(type: 4)
        file.message(21, [.time(testTime), .code(0, 0), .code(1, 0)], local: 1)
        file.message(20, [.time(testTime), .i32(0, 1 << 30), .i32(1, -(1 << 29)), .u16(2, 3000), .u8(3, 120),
                          .u8(4, 80), .u32(5, 0), .u16(6, 2500), .i8(13, -4), .u16(7, 210)], local: 2)
        file.message(21, [.time(testTime + 1), .code(0, 0), .code(1, 4)], local: 1)
        file.message(21, [.time(testTime + 61), .code(0, 0), .code(1, 0)], local: 1)
        // A newer layout: altitude and speed in the wide fields, position and heart rate missing.
        file.message(20, [.time(testTime + 62), .u32(78, 3500), .u32(73, 1000), .u32(5, 250), .u8(3, nil)], local: 3)
        file.message(21, [.time(testTime + 63), .code(0, 0), .code(1, 4)], local: 1)
        file.message(19, [.time(testTime + 63), .u32(2, testTime), .u32(7, 63_000), .u32(8, 3000),
                          .u32(9, 250), .u8(15, 118)], local: 4)
        file.message(216, [.time(testTime + 63), .u16(0, 18), .u16(1, 0), Field(2, .uint32, [1000, 2000]),
                           Field(6, .uint8, [100, 130]), .u8(11, 190)], local: 5)
        file.message(12, [.code(0, 17), .text(3, "Hike", size: 8)], local: 6)
        file.message(18, [.time(testTime + 63), .u32(2, testTime), .code(5, 17), .code(6, 0), .u32(7, 63_000),
                          .u32(8, 3000), .u32(59, 2000), .u32(9, 250), .u16(11, 12), .u16(22, 5), .u16(23, 1),
                          .u8(16, 118), .u8(24, 23), .u8(137, 5), .i32(168, 30 * 65536), .u16(204, 4200),
                          .u8(215, 70), .u8(216, 64)], local: 7)
        file.message(34, [.time(testTime + 63), .u32(5, testTime + 63 + 3600)], local: 8)
        let watch = try GarminFile(file.file())
        let activity = try #require(watch.activity)
        #expect(watch.kind == .activity && watch.utcOffset == 3600)

        let session = try #require(activity.sessions.first)
        #expect(session.sport == .hiking && session.name == "Hike" && session.start == Self.date(testTime))
        #expect(session.elapsedTime == 63 && session.timerTime == 3 && session.movingTime == 2)
        #expect(session.distance == 2.5 && session.calories == 12 && session.ascent == 5 && session.descent == 1)
        #expect(session.aerobicTrainingEffect == 2.3 && session.anaerobicTrainingEffect == 0.5)
        #expect(session.trainingLoad == 30 && session.solarIntensity == 42)
        #expect(session.bodyBatteryStart == 70 && session.bodyBatteryEnd == 64)
        #expect(session.heartRateZones?.upperLimits == [100, 130] && session.heartRateZones?.times == [1, 2])
        #expect(session.heartRateZones?.maximumHeartRate == 190)
        #expect(activity.laps.map(\.averageHeartRate) == [118])
        #expect(activity.pauses == [DateInterval(start: Self.date(testTime + 1), end: Self.date(testTime + 61))])

        let track = activity.track
        #expect(track.count == 2)
        #expect(track[0] == TrackPoint(
            time: Self.date(testTime), latitude: 90, longitude: -45, altitude: 100, distance: 0, speed: 2.5,
            heartRate: 120, cadence: 80, temperature: -4, power: 210))
        #expect(track[1] == TrackPoint(time: Self.date(testTime + 62), altitude: 200, distance: 2.5, speed: 1))
    }
}
