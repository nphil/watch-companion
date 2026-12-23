import Foundation

/// Collects all-day data. Days are assigned at the end, once the time zone is known.
struct MonitoringReader {
    private var result = Monitoring()
    private var isEmpty = true
    /// The last full monitoring timestamp: what 16-bit timestamps are relative to.
    private var reference: UInt32 = 0

    mutating func read(_ message: FitMessage) {
        isEmpty = false
        switch message.number {
        case MessageNumber.monitoring: readMonitoring(message)
        case MessageNumber.monitoringInformation: readInformation(message)
        case MessageNumber.stress: readStress(message)
        case MessageNumber.breathing:
            // Negative values say why there is no measurement.
            guard let time = message.date, let rate = message.number(0, scale: 100), rate > 0 else { return }
            result.breathing.append(Sample(time: time, value: rate))
        case MessageNumber.bloodOxygen:
            guard let time = message.date, let percent = message.integer(0), (1...100).contains(percent) else { return }
            let value = BloodOxygen(percent: percent, confidence: message.integer(1), mode: message.integer(2))
            result.bloodOxygen.append(Sample(time: time, value: value))
        case MessageNumber.restingHeartRate:
            guard let time = message.date else { return }
            result.restingHeartRate.append(
                RestingHeartRate(time: time, average: message.integer(0), today: message.integer(1)))
        case MessageNumber.altitude:
            guard let time = message.date, let metres = message.number(0, scale: 5, offset: 500) else { return }
            result.altitude.append(Sample(time: time, value: metres))
        default: break
        }
    }

    private mutating func readInformation(_ message: FitMessage) {
        reference = message.timestamp ?? reference
        result.restingEnergyPerDay = message.integer(5) ?? result.restingEnergyPerDay
        // One goal per kind of movement, in the order of the kinds in field 1.
        let goals = message.integers(7)
        if let walking = message.integers(1).firstIndex(of: ActivityType.walking.rawValue),
           walking < goals.count, let goal = goals[walking] {
            result.stepGoal = goal
        }
    }

    private mutating func readStress(_ message: FitMessage) {
        guard let time = message.date(1) else { return }
        // Negative values say why there is no measurement.
        if let stress = message.integer(0), (0...100).contains(stress) {
            result.stress.append(Sample(time: time, value: stress))
        }
        if let charge = message.integer(3), (0...100).contains(charge) {
            result.bodyBattery.append(Sample(time: time, value: charge))
        }
    }

    private mutating func readMonitoring(_ message: FitMessage) {
        let seconds: UInt32
        if let full = message.timestamp {
            seconds = full
        } else if let short = message.integer(26), reference != 0 {
            // The nearest moment with these low 16 bits. The watch writes some messages a little out of order,
            // so the last hour before the reference counts as earlier, everything else as later.
            let ahead = UInt16(truncatingIfNeeded: short) &- UInt16(truncatingIfNeeded: reference)
            seconds = ahead < 0xF000 ? reference &+ UInt32(ahead) : reference &- (0x10000 - UInt32(ahead))
        } else {
            return
        }
        reference = seconds
        guard let time = WatchTime.date(Int(seconds)) else { return }

        if let rate = message.integer(27), rate > 0 { result.heartRate.append(Sample(time: time, value: rate)) }

        var activity = message.integer(5).map(ActivityType.init)
        if let combined = message.integer(24) {
            let type = ActivityType(rawValue: combined & 0x1F)
            activity = activity ?? type
            result.activityStates.append(Sample(time: time, value: ActivityState(type: type, intensity: combined >> 5)))
        }

        if let activity {
            let count = message.integer(3)
            let total = ActivityTotal(
                time: time, day: LocalDay(daysSince1970: 0), activity: activity,
                steps: activity.countsSteps ? count : nil,
                cycles: activity.countsSteps ? nil : count.map { Double($0) / 2 },
                distance: message.number(2, scale: 100), activeCalories: message.integer(19),
                activeTime: message.number(4, scale: 1000))
            if count != nil || total.distance != nil || total.activeCalories != nil || total.activeTime != nil {
                result.totals.append(total)
            }
        }

        let moderate = message.integer(33), vigorous = message.integer(34)
        if moderate != nil || vigorous != nil {
            let minutes = IntensityMinutes(moderate: moderate ?? 0, vigorous: vigorous ?? 0)
            result.intensityMinutes.append(Sample(time: time, value: minutes))
        }
        let moderateTotal = message.integer(37), vigorousTotal = message.integer(38)
        if moderateTotal != nil || vigorousTotal != nil {
            let minutes = IntensityMinutes(moderate: moderateTotal ?? 0, vigorous: vigorousTotal ?? 0)
            result.intensityTotals.append(IntensityTotal(time: time, day: LocalDay(daysSince1970: 0), minutes: minutes))
        }
        let ascent = message.number(35, scale: 1000), descent = message.number(36, scale: 1000)
        if ascent != nil || descent != nil {
            result.climbTotals.append(
                ClimbTotal(time: time, day: LocalDay(daysSince1970: 0), ascent: ascent ?? 0, descent: descent ?? 0))
        }
    }

    /// A total stamped exactly midnight closes the day before; the zeros that open the new day do not.
    func finished(utcOffset: Int) -> Monitoring? {
        guard !isEmpty else { return nil }
        var result = result
        result.utcOffset = utcOffset
        func day(_ time: Date, isZero: Bool) -> LocalDay {
            LocalDay(isZero ? time : time - 1, utcOffset: utcOffset)
        }
        for i in result.totals.indices {
            let total = result.totals[i]
            let isZero = (total.steps ?? 0) == 0 && (total.cycles ?? 0) == 0 && (total.distance ?? 0) == 0
                && (total.activeCalories ?? 0) == 0 && (total.activeTime ?? 0) == 0
            result.totals[i].day = day(total.time, isZero: isZero)
        }
        for i in result.intensityTotals.indices {
            let total = result.intensityTotals[i]
            result.intensityTotals[i].day = day(
                total.time, isZero: total.minutes == IntensityMinutes(moderate: 0, vigorous: 0))
        }
        for i in result.climbTotals.indices {
            let total = result.climbTotals[i]
            result.climbTotals[i].day = day(total.time, isZero: total.ascent == 0 && total.descent == 0)
        }
        return result
    }
}
