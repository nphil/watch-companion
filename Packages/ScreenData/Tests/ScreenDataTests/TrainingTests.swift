import Foundation
import Testing
import WatchData
@testable import ScreenData

struct TrainingTests {
    static let day = 20809  // a Tuesday
    static let noon = day * 86400 + 43200

    static func date(_ daysBack: Int) -> Date { Date(timeIntervalSince1970: Double(noon - daysBack * 86400)) }

    static func page(_ metrics: TrainingMetrics) throws -> TrainingPage? {
        var report = WatchReport(utcOffset: 0)
        report.metrics = metrics
        return try pages([report]).training(now: Double(noon) / 60)
    }

    @Test func aRecoveryThatIsOverLeaves() throws {
        var metrics = TrainingMetrics()
        metrics.recovery = [RecoveryTime(start: Self.date(2), minutes: 24 * 60)]
        #expect(try Self.page(metrics) == nil)
        // Without an activity it counts from when it was measured.
        metrics.recovery = [RecoveryTime(start: Self.date(1), minutes: 48 * 60)]
        #expect(try Self.page(metrics)?.recovery == .init(left: 1440, end: Double(Self.noon) / 60 + 1440, share: 0.5))
    }

    @Test func weeksKeepTheirPlace() throws {
        var metrics = TrainingMetrics()
        // Monday of this week, Sunday of the last, and one of four weeks ago; no band.
        metrics.load = [(1, 300), (2, 200), (28, 100)].map { TrainingLoad(time: Self.date($0.0), acute: $0.1) }
        let load = try #require(try Self.page(metrics)?.load)
        #expect(load.weeks == [nil, nil, nil, 100, nil, nil, 200, 300])
        #expect(load.value == 300 && load.optimal == nil)
    }
}
