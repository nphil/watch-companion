import Foundation
import Testing
@testable import ScreenData

/// The sample takes the same way as a real watch, so this follows whole pages from file to screen.
struct SampleTests {
    static let day = 20809
    static let midnight = Double(day) * 1440

    static func sample(_ state: SampleWatch.State) throws -> SampleWatch {
        try SampleWatch(state, day: day, folder: testFolder.appending(path: UUID().uuidString))
    }

    @Test func aNormalDay() throws {
        let sample = try Self.sample(.normal), pages = sample.pages, m = Self.midnight
        let ring = try pages.ring(around: nil, keeping: Ring(), isNew: false)
        #expect(ring.range?.upperBound == m + 970)
        #expect(ring.range?.lowerBound == m - 29 * 1440)
        #expect(ring.doing(at: m + 600) == .hiking)
        #expect(ring.stage(at: m + 200) != nil)
        #expect(ring.sunEdge(at: m + 447)?.isRise == true)
        let sheet = try #require(ring.daySoFar(at: m + 970))
        #expect((25_000...32_000).contains(sheet.steps))
        #expect((2800...3700).contains(sheet.calories ?? 0))
        #expect(abs(Double(sheet.hours.reduce(0, +)) - Double(sheet.steps)) < 2)
        guard case .slept(let night) = sheet.night else { Issue.record("no night"); return }
        #expect(night.score == 86)
        #expect(Clock.ofDay(night.start) == 22 * 60 + 12)
        #expect(SleepStage.allCases.reduce(0) { $0 + night.minutes($1) } == 486)
        // Further back is read when it is turned to.
        let back = try pages.ring(around: m - 15 * 1440, keeping: ring, isNew: false)
        #expect(back.weeks.count > ring.weeks.count && back.isWorn(at: m - 15 * 1440))

        let vitals = try pages.vitals(on: Self.day)
        #expect(vitals.map(\.kind) == [.restingHeart, .variability, .breathing, .oxygen])
        #expect(vitals.allSatisfy { $0.usual != nil && (0...1).contains($0.place($0.value)) })
        #expect(vitals.map { $0.value.rounded() } == [48, 64, 14, 95])
    }

    @Test func isMadeOnlyOnce() throws {
        let folder = testFolder.appending(path: UUID().uuidString), mark = folder.appending(path: "made")
        func steps(_ state: SampleWatch.State, _ maker: String?) throws -> Int? {
            let sample = try SampleWatch(state, day: Self.day, folder: folder, maker: maker)
            defer { try? sample.finishSync() }
            return try sample.pages.ring(around: nil, keeping: Ring(), isNew: false).daySoFar(at: Self.midnight + 900)?.steps
        }
        func made() -> Date? {
            (try? FileManager.default.attributesOfItem(atPath: mark.path))?[.modificationDate] as? Date
        }
        let first = try steps(.normal, "a"), time = try #require(made())
        #expect(try steps(.normal, "a") == first && first != nil && made() == time, "used again")
        _ = try steps(.normal, "b")
        #expect(try made() != time && String(contentsOf: mark, encoding: .utf8) == "b normal \(Self.day)", "another build")
        _ = try steps(.nosleep, "b")
        #expect(try String(contentsOf: mark, encoding: .utf8) == "b nosleep \(Self.day)", "another state")
        _ = try steps(.syncing, "b")
        #expect(made() == nil, "a finished sync is not what the next start wants")
        #expect(try steps(.normal, nil) == first && made() == nil, "nothing is kept unless asked")
    }

    @Test func training() throws {
        let sample = try Self.sample(.normal)
        let page = try #require(try sample.pages.training(now: sample.now))
        #expect(page.recovery?.left == 34 * 60 && page.recovery?.end == Self.midnight + 2 * 1440 + 132)
        #expect((0.04...0.06).contains(page.recovery?.share ?? 0))
        #expect(page.load?.weeks == [286, 341, 305, 392, 418, 377, 446, 512] && page.load?.optimal == 320...560)
        #expect(page.fitness?.course.count == 24 && page.fitness?.value == 49)
        #expect(page.readiness.count == 480 && page.headline == .readiness(74))
        #expect(page.intensity?.weeks.count == 8 && (page.intensity?.this.total ?? 0) > 0)
        #expect(try Self.sample(.fresh).pages.training(now: sample.now) == nil)
    }

    @Test func sleepAndActivities() throws {
        let sample = try Self.sample(.normal), pages = sample.pages
        let history = try pages.sleepHistory()
        let sleep = try pages.sleep(on: Self.day, history: history, isNewest: true) { Ring() }
        #expect((Self.day - 6...Self.day).allSatisfy { history.days[$0]?.night != nil } && sleep.usual != nil)
        #expect(sleep.night?.value(.heart, at: Self.midnight + 100) != nil)

        let rows = try pages.activities(limit: 50)
        #expect(rows.count == 8 && rows.first?.name == "Walnut Creek loop" && rows.first?.day == Self.day)
        let page = try #require(try pages.activity(rows[0].id))
        #expect(page.hasRoute && page.route.count <= 1401)
        #expect(abs((page.moment(at: 1)?.distance ?? 0) - 17864) < 60)
        #expect(page.bars(144).count == 144)
        #expect(abs(page.zones.values.reduce(0, +) - 339) < 2)
        #expect(page.zones.count == 4)
        let runRow = try #require(rows.first { $0.doing == .running })
        let run = try #require(try pages.activity(runRow.id))
        #expect(!run.hasRoute && run.moments.count == Pages.momentCount && run.route.isEmpty)
        #expect(abs((run.moment(at: 0.5)?.minute ?? 0) - (run.row.start + 18)) < 0.3)
    }

    @Test func battery() throws {
        let page = try #require(try Self.sample(.normal).pages.battery())
        #expect((10...25).contains(page.daysLeft))
        #expect(page.light.count == 21 && page.light.max() == 1)
        #expect(page.empty > page.now.minute && page.levels.first?.percent == 100)
    }

    @Test func theFirstHoursOfANewWatch() throws {
        let pages = try Self.sample(.fresh).pages
        let ring = try pages.ring(around: nil, keeping: Ring(), isNew: false)
        #expect(ring.range?.lowerBound == Self.midnight + 885)
        #expect(ring.night(of: Self.day) == .none)
        #expect((ring.daySoFar(at: Self.midnight + 970)?.steps ?? 0) > 0)
        #expect(try pages.vitals(on: Self.day).isEmpty)
        #expect(try pages.battery() == nil)
        #expect(try pages.activities(limit: 5).isEmpty)
    }

    @Test func aNightOffTheWrist() throws {
        let ring = try Self.sample(.nosleep).pages.ring(around: nil, keeping: Ring(), isNew: false)
        #expect(ring.night(of: Self.day) == .notWorn(from: Self.midnight - 115, to: Self.midnight + 440))
        #expect(!ring.isWorn(at: Self.midnight + 100))
    }

    @Test func dataThatArrivesLater() throws {
        let sample = try Self.sample(.syncing)
        let ring = try sample.pages.ring(around: nil, keeping: Ring(), isNew: false)
        #expect(ring.range?.upperBound == Self.midnight + 920)
        try sample.finishSync()
        let later = try sample.pages.ring(around: nil, keeping: ring, isNew: true)
        #expect(later.range?.upperBound == Self.midnight + 970)
    }
}
