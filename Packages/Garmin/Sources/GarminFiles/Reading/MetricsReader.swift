import Foundation
import WatchData

/// Collects night heart rate variability and training values.
struct MetricsReader {
    private(set) var variability: HeartRateVariability?
    private(set) var metrics: TrainingMetrics?

    mutating func read(_ message: FitMessage) {
        switch message.number {
        case MessageNumber.hrvValue:
            guard let time = message.date, let value = message.number(0, scale: 128) else { return }
            if variability == nil { variability = HeartRateVariability() }
            variability?.values.append(Sample(time: time, value: value))
        case MessageNumber.hrvSummary:
            guard let time = message.date else { return }
            if variability == nil { variability = HeartRateVariability() }
            variability?.summary = HRVSummary(
                time: time, weeklyAverage: message.number(0, scale: 128),
                lastNightAverage: message.number(1, scale: 128),
                lastNightFiveMinuteHigh: message.number(2, scale: 128),
                baselineLowUpper: message.number(3, scale: 128),
                baselineBalancedLower: message.number(4, scale: 128),
                baselineBalancedUpper: message.number(5, scale: 128),
                status: message.integer(6).flatMap(HRVStatus.init))
        default:
            var metrics = metrics ?? TrainingMetrics()
            if add(message, to: &metrics) { self.metrics = metrics }
        }
    }

    private func add(_ message: FitMessage, to metrics: inout TrainingMetrics) -> Bool {
        if message.number == MessageNumber.maximumOxygenUptake {
            guard let time = message.date(0) ?? message.date, let value = message.number(2, scale: 10) else {
                return false
            }
            metrics.vo2Max.append(VO2Max(time: time, value: value, sport: message.integer(5),
                                         fitnessAge: message.integer(3)))
            return true
        }
        if message.number == MessageNumber.recovery {
            guard let start = message.date(1), let minutes = message.integer(0) else { return false }
            metrics.recovery.append(RecoveryTime(start: start, minutes: minutes))
            return true
        }
        guard let time = message.date else { return false }
        switch message.number {
        case MessageNumber.physiologicalMetrics:
            // Stored as metabolic equivalents times 65536; one equivalent is 3.5 ml/kg/min.
            guard let value = message.number(7, scale: 65536 / 3.5), value > 0 else { return false }
            metrics.vo2Max.append(VO2Max(time: time, value: value, sport: message.integer(11)))
        case MessageNumber.userMetrics:
            guard let value = message.number(0, scale: 1024 / 3.5), value > 0 else { return false }
            metrics.vo2Max.append(VO2Max(time: time, value: value, sport: message.integer(44)))
        case MessageNumber.trainingReadiness:
            metrics.readiness.append(TrainingReadiness(
                time: time, score: message.integer(0), level: message.integer(1), sleepScore: message.integer(4),
                recoveryTime: message.integer(7), weeklyHRVAverage: message.number(21, scale: 128),
                acuteLoad: message.integer(22)))
        case MessageNumber.trainingStatus:
            metrics.status.append(TrainingStatus(
                time: time, status: message.integer(2), weeklyLoad: message.integer(5),
                targetLoadMinimum: message.integer(6), targetLoadMaximum: message.integer(7)))
        case MessageNumber.trainingLoad:
            metrics.load.append(TrainingLoad(
                time: time, acute: message.integer(3), chronic: message.integer(4),
                acuteChronicRatio: message.number(5, scale: 10)))
        case MessageNumber.racePrediction:
            metrics.racePredictions.append(RacePrediction(
                time: time, fiveKilometres: message.integer(1), tenKilometres: message.integer(2),
                halfMarathon: message.integer(3), marathon: message.integer(4)))
        case MessageNumber.enduranceScore:
            guard let score = message.integer(0) else { return false }
            metrics.endurance.append(EnduranceScore(time: time, score: score, level: message.integer(1)))
        case MessageNumber.hillScore:
            guard let score = message.integer(0) else { return false }
            metrics.hill.append(HillScore(
                time: time, score: score, strength: message.integer(1), endurance: message.integer(2),
                level: message.integer(4)))
        case MessageNumber.acclimatization:
            metrics.acclimatization.append(Acclimatization(
                time: time, altitudeAcclimatization: message.integer(4), altitude: message.integer(11)))
        case MessageNumber.sleepNeed:
            metrics.sleepNeed.append(SleepNeed(
                time: time, usualMinutes: message.integer(0), tonightMinutes: message.integer(1)))
        case MessageNumber.thresholds:
            let value = Thresholds(
                time: time, functionalThresholdPower: message.integer(4), runningPower: message.integer(7),
                runningHeartRate: message.integer(8), cyclingHeartRate: message.integer(9))
            guard value.functionalThresholdPower != nil || value.runningPower != nil || value.runningHeartRate != nil
                || value.cyclingHeartRate != nil else { return false }
            metrics.thresholds.append(value)
        default:
            return false
        }
        return true
    }
}
