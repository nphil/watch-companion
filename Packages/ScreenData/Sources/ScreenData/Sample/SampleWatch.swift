import Foundation
import WatchData
import WatchStore

/// A watch with made-up data in a store of its own, read the same way as a real one.
public final class SampleWatch: Sendable {
    /// The days that are not normal, by the names the design uses.
    public enum State: String, CaseIterable, Sendable {
        case normal, fresh, away, nosleep, syncing, nohome, new
        /// The same day at five past eight.
        case morning
        /// The normal day after three years with the watch: for pages about months and years.
        case years
    }

    /// The day all pictures show: Tuesday, December 22, 2026.
    public static let pictureDay = 20_809

    public let state: State
    public let store: WatchStore
    public let pages: Pages
    /// The moment it is, on the watch's clock.
    public let now: Double
    private let world: SampleWorld
    private let past: SampleYears?
    private let mark: URL

    /// Files go into `folder`, which is emptied first. `day` in days since 1970 becomes the last day. Making weeks of
    /// data takes seconds in a build for testing: with `maker`, whatever tells one build from another, a folder that
    /// the same build filled with the same data is used again.
    public init(_ state: State, day: Int, folder: URL, maker: String? = nil) throws {
        mark = folder.appending(path: "made")
        let made = maker.map { "\($0) \(state.rawValue) \(day)" }
        let isThere = made != nil && (try? String(contentsOf: mark, encoding: .utf8)) == made
        if !isThere {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        self.state = state
        world = SampleWorld(day: day)
        past = state == .years ? SampleYears(day: day) : nil
        store = try WatchStore(folder: folder, reader: SampleReader(world: world, past: past, state: state))
        pages = Pages(store: store, phoneOffset: SampleWorld.offset)
        let minute = switch state {
        case .away: 18 * 60 + 20
        case .morning: SampleReader.morning + 5
        default: 16 * 60 + 12
        }
        now = Double(day * 1440 + minute)
        guard !isThere else { return }
        try fill()
        try made?.write(to: mark, atomically: true, encoding: .utf8)
    }

    private func fill() throws {
        if let past { try store.add(past.history(world), utcOffset: SampleWorld.offset) }
        for week in stride(from: SampleWorld.days / 7, through: 0, by: -1) { try add("days \(week)") }
        guard state != .fresh else { return }
        for night in world.nights.indices where !(state == .nosleep && night == 0) { try add("night \(night)") }
        for outing in world.outings.indices.reversed() where !(state == .morning && world.outings[outing].start > 0) {
            try add("outing \(outing)")
        }
        try add("training 0")
    }

    /// The route the long hike was planned on: the walk leaves it once.
    public var plannedHike: [(latitude: Double, longitude: Double, elevation: Double)] { world.hike.points }

    /// Brings what was still on its way.
    public func finishSync() throws {
        guard state == .syncing else { return }
        try? FileManager.default.removeItem(at: mark)  // no longer what the next start wants
        try add("rest 0")
    }

    private func add(_ piece: String) throws {
        _ = try store.importFile(Array(piece.utf8), source: piece, defaultUTCOffset: SampleWorld.offset)
    }
}

/// Its files hold only the name of a piece of the made-up world.
struct SampleReader: WatchReader {
    let world: SampleWorld
    let past: SampleYears?
    let state: SampleWatch.State
    let version = 1

    static let newest = 16 * 60 + 10, beforeSync = 15 * 60 + 20, morning = 8 * 60

    func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool { false }

    func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? {
        let words = String(decoding: bytes, as: UTF8.self).split(separator: " ")
        guard words.count == 2, let number = Int(words[1]) else { return nil }
        var report = WatchReport(key: String(decoding: bytes, as: UTF8.self), utcOffset: SampleWorld.offset)
        switch words[0] {
        case "days": days(number, &report)
        case "rest": report.monitoring = monitoring(from: Self.beforeSync, to: Self.newest)
        case "night": night(world.nights[number], &report)
        case "training":
            report.metrics = training()
            report.monitoring = intensity()
        case "outing": report.activity = world.recording(of: number)
        case "past": if let past { report.activity = past.recording(of: number, world) }
        default: return nil
        }
        return report
    }

    private func days(_ week: Int, _ report: inout WatchReport) {
        let last = switch state {
        case .syncing: Self.beforeSync
        case .morning: Self.morning
        default: Self.newest
        }
        let end = week == 0 ? last : (1 - week * 7) * 1440 - 5
        let from = state == .fresh ? 14 * 60 + 45 : max((-week * 7 - 6) * 1440, world.first)
        guard from < end else { return }
        report.monitoring = monitoring(from: from, to: end)
        // Charged twenty days ago; how much light each day since had.
        let light = [0.5, 0.3, 0.9, 1.7, 1.2, 0.4, 0.3, 0.6, 0.2, 0.5, 1.8, 1.4, 0.4, 0.3, 0.5, 0.4, 0.7, 1.9, 0.5, 0.4, 2.1]
        guard state != .fresh else { return report.battery = [BatteryReading(time: world.date(Double(end)), level: 49)] }
        for t in stride(from: from, through: end, by: 180) {
            let days = Double(t - (-20 * 1440 + 9 * 60)) / 1440
            if days < 0 {
                report.battery.append(BatteryReading(time: world.date(Double(t)), level: max(12, 44 + (days + 10) * -3.4)))
                continue
            }
            let saved = light.prefix(Int(days)).reduce(0, +) * 1.1
            report.battery.append(BatteryReading(time: world.date(Double(t)), level: (100 - days * 3.35 + saved).rounded()))
            let hour = (t % 1440 + 1440) % 1440 / 60
            if (9...16).contains(hour) {
                let share = light[min(Int(days + 0.375), 20)] / 2.1
                report.solar.append(SolarReading(time: world.date(Double(t)), level: Int(share * 90)))
            }
        }
    }

    /// Off the wrist from ten in the evening until after breakfast.
    private func isOff(_ t: Int) -> Bool { state == .nosleep && t >= -115 && t < 440 }

    private func monitoring(from: Int, to: Int) -> Monitoring {
        var result = Monitoring()
        result.utcOffset = SampleWorld.offset
        result.restingEnergyPerDay = 1757
        result.stepGoal = 8000
        var before = (steps: 0.0, floors: 0.0, calories: 0.0)
        if state == .fresh {
            let i = (from - world.first) / 5
            before = (world.steps[i], world.floors[i], world.calories[i])
        }
        for t in stride(from: from, through: to, by: 5) {
            let i = (t - world.first) / 5, time = world.date(Double(t))
            guard !isOff(t) else { continue }
            result.heartRate.append(Sample(time: time, value: Int(world.heart[i].rounded())))
            result.bodyBattery.append(Sample(time: time, value: Int(world.energy[i].rounded())))
            result.stress.append(Sample(time: time, value: Int(world.stress[i].rounded())))
            let day = LocalDay(time, utcOffset: SampleWorld.offset)
            let steps = world.steps[i] - before.steps
            result.totals.append(ActivityTotal(
                time: time, day: day, activity: .walking, steps: Int(steps), distance: steps * 0.74,
                activeCalories: Int(world.calories[i] - before.calories)))
            result.climbTotals.append(ClimbTotal(
                time: time, day: day, ascent: (world.floors[i] - before.floors) * 3.05, descent: 0))
            if let night = world.nights.first(where: { Double(t) >= $0.start && Double(t) < $0.end }), t % 10 == 0 {
                result.breathing.append(Sample(time: time, value: night.breathing + 0.3 * sin(Double(t) / 9)))
                result.bloodOxygen.append(Sample(time: time, value: BloodOxygen(percent: night.oxygen)))
            }
        }
        if state != .fresh {
            for day in Int((Double(from) / 1440).rounded(.down))...Int((Double(to) / 1440).rounded(.down)) {
                let value = [48, 50, 53, 49, 47, 48, 51][abs(day) % 7]
                let t = min(max(day * 1440 + 420, from), to)
                result.restingHeartRate.append(RestingHeartRate(time: world.date(Double(t)), today: value))
            }
        }
        return result
    }

    /// The weeks of the world, with more on the days of the long walks.
    private func intensity() -> Monitoring {
        var result = Monitoring()
        result.utcOffset = SampleWorld.offset
        for back in 0..<28 {
            let time = world.date(Double(-back * 1440 + (back == 0 ? 15 * 60 : 20 * 60)))
            let pattern = [28, 0, 16, 34, 0, 62, 12][back % 7]
            result.intensityTotals.append(IntensityTotal(
                time: time, day: LocalDay(time, utcOffset: SampleWorld.offset), moderate: pattern + (back * 5) % 11,
                vigorous: pattern / 6))
        }
        return result
    }

    /// The recovery begins with the end of the hike; loads and VO2 max are the design's.
    private func training() -> TrainingMetrics {
        var result = TrainingMetrics()
        let hike = world.outings[0].end, last = Double(Self.beforeSync)
        result.recovery = [RecoveryTime(start: world.date(hike), minutes: 16 * 60 + 12 + 34 * 60 - Int(hike))]
        for (i, load) in [286, 341, 305, 392, 418, 377, 446, 512].enumerated() {
            result.status.append(TrainingStatus(
                time: world.date(last - Double(7 - i) * 7 * 1440), weeklyLoad: load, targetLoadMinimum: 320, targetLoadMaximum: 560))
        }
        for (i, value) in [42.0, 43, 43, 42, 43, 44, 45, 45, 44, 45, 45, 46, 45, 45, 46, 46, 46, 47, 47, 48, 47, 48, 48, 49]
            .enumerated() {
            result.vo2Max.append(VO2Max(time: world.date(last - Double(23 - i) * 30.4 * 1440), value: value))
        }
        // Sixteen months of mornings; this one is before the hike.
        for back in 0..<480 {
            let wave = 17 * sin(Double(back) / 11) + 12 * sin(Double(back) / 2.3) + 6 * sin(Double(back) / 61)
            let night = world.nights[min(back, world.nights.count - 1)]
            result.readiness.append(TrainingReadiness(
                time: world.date(Double(-back * 1440 + 6 * 60 + 20)), score: back == 0 ? 74 : Int((66 + wave).rounded()),
                sleepScore: back == 0 ? night.score : Int((76 + wave / 2).rounded()),
                recoveryTime: back == 0 ? 9 * 60 : (back % 4) * 7 * 60,
                weeklyHRVAverage: back == 0 ? 60 : (60 + wave / 5).rounded()))
        }
        return result
    }

    private func night(_ night: SampleWorld.Rest, _ report: inout WatchReport) {
        var sleep = Sleep()
        sleep.start = world.date(night.start)
        sleep.end = world.date(night.end)
        let part = { (more: Int) in min(max(night.score + more, 0), 100) }
        sleep.score = SleepScore(
            overall: night.score, quality: part(-1), duration: part(5), recovery: part(2), deep: part(-7),
            light: part(3), rem: part(-3), restlessness: part(-11), awakeTime: part(8))
        sleep.awakenings = night.stages.filter { $0.level == .awake }.count
        sleep.restlessMoments = 40 - night.score / 3
        if let nap = [-1: (13 * 60 + 10, 13 * 60 + 40), -4: (15 * 60 + 5, 15 * 60 + 27)][night.day] {
            let midnight = Double(night.day) * 1440
            sleep.naps = [Nap(start: world.date(midnight + Double(nap.0)), end: world.date(midnight + Double(nap.1)),
                              isDeleted: false)]
        }
        // What the watch wanted the evening before; after the newest night, what it wants for the next one.
        var metrics = TrainingMetrics()
        metrics.sleepNeed = [SleepNeed(time: world.date(night.start - 40), usualMinutes: 480,
                                       tonightMinutes: 490 + abs(night.day) % 3 * 10)]
        if night.day == 0 {
            metrics.sleepNeed.append(SleepNeed(time: world.date(night.end + 30), usualMinutes: 480, tonightMinutes: 505))
        }
        report.metrics = metrics
        sleep.stages = night.stages.map {
            WatchData.SleepStage(start: world.date($0.start), end: world.date($0.end), level: $0.level)
        }
        report.sleep = sleep
        var variability = HeartRateVariability()
        variability.summary = HRVSummary(
            time: world.date(night.end), weeklyAverage: 60, lastNightAverage: Double(night.variability),
            baselineBalancedLower: 52, baselineBalancedUpper: 71,
            status: night.variability < 52 ? .low : .balanced)
        report.heartRateVariability = variability
    }
}
