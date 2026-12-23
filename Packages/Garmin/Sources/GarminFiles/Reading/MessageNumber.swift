import Foundation
import WatchData

/// Numbers of the messages that are read. Sources and certainty: the README.
enum MessageNumber {
    static let fileIdentity: UInt16 = 0
    static let sport: UInt16 = 12
    static let session: UInt16 = 18
    static let lap: UInt16 = 19
    static let record: UInt16 = 20
    static let event: UInt16 = 21
    static let deviceInformation: UInt16 = 23
    static let activity: UInt16 = 34
    static let monitoring: UInt16 = 55
    static let userMetrics: UInt16 = 79
    static let monitoringInformation: UInt16 = 103
    static let battery: UInt16 = 104
    static let physiologicalMetrics: UInt16 = 140
    static let timestampCorrelation: UInt16 = 162
    static let restingHeartRate: UInt16 = 211
    static let timeInZone: UInt16 = 216
    static let stress: UInt16 = 227
    static let maximumOxygenUptake: UInt16 = 229
    static let trainingStatus: UInt16 = 232
    static let metricsTime: UInt16 = 241
    static let bloodOxygen: UInt16 = 269
    static let sleepInformation: UInt16 = 273
    static let sleepLevel: UInt16 = 275
    static let altitude: UInt16 = 279
    static let acclimatization: UInt16 = 281
    static let recovery: UInt16 = 284
    static let breathing: UInt16 = 297
    static let solar: UInt16 = 318
    static let racePrediction: UInt16 = 339
    static let sleepAssessment: UInt16 = 346
    static let thresholds: UInt16 = 356
    static let trainingReadiness: UInt16 = 369
    static let hrvSummary: UInt16 = 370
    static let hrvValue: UInt16 = 371
    static let trainingLoad: UInt16 = 378
    static let restlessMoments: UInt16 = 382
    static let skinTemperature: UInt16 = 398
    static let hillScore: UInt16 = 402
    static let enduranceScore: UInt16 = 403
    static let sleepNeed: UInt16 = 410
    static let nap: UInt16 = 412
}

extension FitMessage {
    /// The message's timestamp as a date.
    var date: Date? { timestamp.flatMap { WatchTime.date(Int($0)) } }

    /// A date held in a field.
    func date(_ field: UInt8) -> Date? { integer(field).flatMap(WatchTime.date) }
}
