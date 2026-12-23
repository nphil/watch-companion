import Foundation
import Testing
@testable import GarminFiles
import WatchData

struct MonitoringTests {
    static let offset = -5 * 3600
    /// Local midnight that follows `testTime`, five hours behind UTC.
    static let midnight = testTime - (testTime + Int(WatchTime.unixEpochOffset) + offset) % 86400 + 86400

    static func date(_ seconds: Int) -> Date { Date(timeIntervalSince1970: WatchTime.unixEpochOffset + Double(seconds)) }

    static func monitoringFile(start: Int, _ content: (inout FitWriter) -> Void) throws -> GarminFile {
        var file = writer(type: 32, created: start)
        file.message(103, [.time(start), .u32(0, start + offset), Field(1, .enumeration, [6, 1]), .u16(5, 1800),
                           Field(7, .uint32, [7000, 7000])])
        content(&file)
        return try GarminFile(file.file())
    }

    static func walking(_ time: Int, steps: Int, calories: Int, centimetres: Int? = nil) -> [Field] {
        var fields: [Field] = [.time(time), .code(5, 6), .u32(3, steps), .u16(19, calories)]
        if let centimetres { fields.append(.u32(2, centimetres)) }
        return fields
    }

    @Test func rebuildsShortTimestampsOverAWrap() throws {
        // Start just before the low 16 bits wrap.
        let start = (testTime & ~0xFFFF) + 0x1_0000 - 30
        let file = try Self.monitoringFile(start: start) { file in
            for (i, time) in [start, start + 60, start + 3600, start + 20_000, start + 80_000].enumerated() {
                file.message(55, [.u16(26, time & 0xFFFF), .u8(27, 60 + i)], local: 1)
            }
        }
        let rates = try #require(file.monitoring?.heartRate)
        #expect(rates.map(\.time) == [start, start + 60, start + 3600, start + 20_000, start + 80_000].map(Self.date))
        #expect(rates.map(\.value) == [60, 61, 62, 63, 64])
    }

    @Test func readsAShortTimestampSlightlyInThePast() throws {
        let file = try Self.monitoringFile(start: testTime) { file in
            file.message(55, [.u16(26, (testTime - 60) & 0xFFFF), .u8(27, 70)], local: 1)
            // Another kind of message with a later time does not move the reference.
            file.message(21, [.time(testTime + 120), .code(0, 54)], local: 2)
            file.message(55, [.u16(26, testTime & 0xFFFF), .u8(27, 71)], local: 1)
            file.message(55, [.u16(26, testTime & 0xFFFF), .u8(27, 0)], local: 1)
        }
        #expect(file.monitoring?.heartRate.map(\.time) == [Self.date(testTime - 60), Self.date(testTime)])
    }

    @Test func turnsTotalsIntoIncrementsAcrossMidnight() throws {
        let midnight = Self.midnight
        let file = try Self.monitoringFile(start: midnight - 7200) { file in
            file.message(55, Self.walking(midnight - 3600, steps: 100, calories: 5, centimetres: 7000), local: 1)
            file.message(55, Self.walking(midnight - 1800, steps: 160, calories: 9), local: 2)
            // The watch closes the day at midnight and opens the new one with zeros at the same moment.
            file.message(55, Self.walking(midnight, steps: 200, calories: 11, centimetres: 14_000), local: 1)
            file.message(55, Self.walking(midnight, steps: 0, calories: 0, centimetres: 0), local: 1)
            file.message(55, Self.walking(midnight + 600, steps: 30, calories: 2), local: 2)
        }
        let monitoring = try #require(file.monitoring)
        #expect(file.utcOffset == Self.offset)
        #expect(monitoring.stepGoal == 7000)
        #expect(monitoring.restingEnergyPerDay == 1800)
        #expect(monitoring.totals.map(\.steps) == [100, 160, 200, 0, 30])

        let yesterday = LocalDay(Self.date(midnight - 1), utcOffset: Self.offset)
        let today = LocalDay(daysSince1970: yesterday.daysSince1970 + 1)
        let increments = monitoring.increments
        #expect(increments.map(\.steps) == [100, 60, 40, 30])
        #expect(increments.map(\.activeCalories) == [5, 4, 2, 2])
        #expect(increments.map(\.distance) == [70, 0, 70, 0])
        #expect(increments.map(\.day) == [yesterday, yesterday, yesterday, today])
        #expect(increments[0].start == yesterday.start(utcOffset: Self.offset))
        #expect(increments[1].start == Self.date(midnight - 3600))
        #expect(increments[3].start == Self.date(midnight))
        #expect(increments.allSatisfy { $0.activity == .walking })
        #expect(file.days == [yesterday, today])
    }

    @Test func countsNothingTwiceAcrossFiles() throws {
        let start = testTime
        let first = try Self.monitoringFile(start: start) { file in
            file.message(55, Self.walking(start, steps: 100, calories: 5), local: 1)
        }
        // The next file repeats the totals reached before it goes on.
        let second = try Self.monitoringFile(start: start + 600) { file in
            file.message(55, Self.walking(start, steps: 100, calories: 5), local: 1)
            file.message(55, Self.walking(start + 600, steps: 130, calories: 6), local: 1)
            // A total that goes down adds nothing.
            file.message(55, Self.walking(start + 900, steps: 20, calories: 6), local: 1)
            file.message(55, Self.walking(start + 1200, steps: 25, calories: 6), local: 1)
        }
        let totals = try #require(first.monitoring?.totals) + (try #require(second.monitoring?.totals))
        #expect(ActivityIncrement.between(totals, utcOffset: Self.offset).map(\.steps) == [100, 30, 5])
    }

    @Test func readsTheAllDaySeries() throws {
        let file = try Self.monitoringFile(start: testTime) { file in
            file.message(227, [.u32(1, testTime), .i16(0, 34), .i16(2, -12), .i8(3, 81)], local: 1)
            file.message(227, [.u32(1, testTime + 60), .i16(0, -2), .i16(2, 102), .i8(3, 80)], local: 1)
            file.message(297, [.time(testTime), .i16(0, 1450)], local: 2)
            file.message(297, [.time(testTime + 60), .i16(0, -200)], local: 2)
            file.message(269, [.time(testTime), .u8(0, 96), .u8(1, 4), .code(2, 3)], local: 3)
            file.message(211, [.time(testTime), .u8(0, 55), .u8(1, 53)], local: 4)
            file.message(279, [.time(testTime), .u32(0, 4000)], local: 5)
            file.message(55, [.time(testTime), .code(24, 2 << 5 | 6)], local: 6)
            file.message(55, [.time(testTime + 60), .u16(33, 1), .u16(34, 2), .u16(37, 3), .u16(38, 4)], local: 7)
            file.message(55, [.time(testTime + 60), .u32(35, 9144), .u32(36, 3000)], local: 8)
            file.message(55, [.time(testTime + 120), .u16(38, 5)], local: 9)
        }
        let monitoring = try #require(file.monitoring)
        #expect(monitoring.stress.map(\.value) == [34])
        #expect(monitoring.bodyBattery.map(\.value) == [81, 80])
        #expect(monitoring.breathing.map(\.value) == [14.5])
        #expect(monitoring.bloodOxygen.map(\.value) == [BloodOxygen(percent: 96, confidence: 4, mode: 3)])
        #expect(monitoring.restingHeartRate == [RestingHeartRate(time: Self.date(testTime), average: 55, today: 53)])
        #expect(monitoring.altitude.map(\.value) == [300])
        #expect(monitoring.activityStates.map(\.value) == [ActivityState(type: .walking, intensity: 2)])
        #expect(monitoring.intensityMinutes.map(\.value) == [IntensityMinutes(moderate: 1, vigorous: 2)])
        #expect(monitoring.intensityTotals.map(\.moderate) == [3, nil])
        #expect(monitoring.intensityTotals.map(\.vigorous) == [4, 5])
        #expect(monitoring.climbTotals.first?.ascent == 9.144)
        #expect(monitoring.climbTotals.first?.floorsClimbed == 3)
        #expect(file.sleep == nil && file.activity == nil && file.metrics == nil && file.heartRateVariability == nil)
    }

    @Test func readsSolarAndBatteryAndTheWatchesOwnTimeZone() throws {
        var file = writer(type: 58)
        file.message(162, [.time(testTime), .u32(3, testTime + 3600)])
        file.message(318, [.time(testTime), .u16(0, 40), .u16(1, 1)], local: 1)
        file.message(104, [.time(testTime), .u8(2, 77)], local: 2)
        file.message(23, [.time(testTime + 60), .u8(0, 0), .u8(32, 76)], local: 3)
        file.message(23, [.time(testTime + 60), .u8(0, 1), .u8(32, 12)], local: 3)
        let watch = try GarminFile(file.file(), defaultUTCOffset: -18_000)
        #expect(watch.kind == .solar)
        #expect(watch.utcOffset == 3600)
        #expect(watch.solar == [SolarReading(time: Self.date(testTime), level: 40, status: 1)])
        #expect(watch.battery.map(\.level) == [77, 76])
        #expect(watch.monitoring == nil)
    }

    @Test func identifiesAFile() throws {
        var file = writer(type: 44)
        file.message(1000, [.u8(0, 1)], local: 1)
        let bytes = file.file()
        let watch = try GarminFile(bytes, defaultUTCOffset: 7200)
        #expect(watch.kind == .metrics)
        #expect(watch.identity.type == 44 && watch.identity.serial == 123 && watch.identity.number == 7)
        #expect(watch.identity.product == 4585)
        #expect(watch.identity.created == Self.date(testTime))
        #expect(watch.identity.byteCount == bytes.count)
        #expect(watch.days == [LocalDay(Self.date(testTime), utcOffset: 7200)])
        #expect(watch.identity == (try GarminFile(bytes)).identity)
        #expect(watch.metrics == nil && watch.monitoring == nil)
    }

    @Test func theReaderKnowsAPieceAgainWhileItGrows() {
        func bytes(_ minutes: Int) -> [UInt8] {
            var file = writer(type: 32)
            for minute in 0..<minutes { file.message(55, [.time(testTime + minute * 60), .u8(27, 60)]) }
            return file.file()
        }
        let reader = GarminReader(), short = bytes(3), long = bytes(5)
        let key = reader.read(short, defaultUTCOffset: 0)?.key
        #expect(key != nil && key == reader.read(long, defaultUTCOffset: 0)?.key)
        #expect(reader.covers(long, short) && !reader.covers(short, long))
        #expect(reader.read(Array("not a file".utf8), defaultUTCOffset: 0) == nil)
    }

    @Test func namesACalendarDay() {
        let day = LocalDay(Date(timeIntervalSince1970: 1_766_361_600), utcOffset: -3600)
        #expect(day.components.year == 2025 && day.components.month == 12 && day.components.day == 21)
    }
}
