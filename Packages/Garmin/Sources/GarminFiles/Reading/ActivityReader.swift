import Foundation
import WatchData

struct ActivityReader {
    private var result = Activity()
    private var isEmpty = true
    private var sportNames: [String?] = []
    /// Heart rate zones by the message they describe and its position.
    private var zones: [(message: Int, index: Int, zones: HeartRateZones)] = []
    private var stoppedAt: Date?

    private(set) var isUnreserved = true

    mutating func reserveCapacity(points: Int) {
        isUnreserved = false
        result.track.reserveCapacity(points)
    }

    /// Older files write altitude and speed in fields 2 and 6, newer ones in 78 and 73.
    private func point(_ message: FitMessage, time: UInt32) -> TrackPoint {
        func degrees(_ field: UInt8) -> Double? {
            message.integer(field).map { Double(Int32(truncatingIfNeeded: $0)) * (180 / 2_147_483_648) }
        }
        func raw(_ newer: UInt8, _ older: UInt8? = nil) -> Double? {
            (message.integer(newer) ?? older.flatMap { message.integer($0) })
                .map { Double(UInt32(truncatingIfNeeded: $0)) }
        }
        return TrackPoint(
            time: Date(timeIntervalSince1970: WatchTime.unixEpochOffset + Double(time)),
            latitude: degrees(0), longitude: degrees(1), altitude: raw(78, 2).map { $0 / 5 - 500 },
            distance: raw(5).map { $0 / 100 }, speed: raw(73, 6).map { $0 / 1000 },
            heartRate: message.integer(3).map { Int(UInt8(truncatingIfNeeded: $0)) },
            cadence: message.integer(4).map { Int(UInt8(truncatingIfNeeded: $0)) },
            temperature: message.integer(13).map { Int(Int8(truncatingIfNeeded: $0)) },
            power: message.integer(7).map { Int(UInt16(truncatingIfNeeded: $0)) })
    }

    mutating func read(_ message: FitMessage) {
        switch message.number {
        case MessageNumber.record:
            guard let time = message.timestamp else { return }
            result.track.append(point(message, time: time))
        case MessageNumber.session: result.sessions.append(session(message))
        case MessageNumber.lap: result.laps.append(lap(message))
        case MessageNumber.sport: sportNames.append(message.text(3))
        case MessageNumber.timeInZone: readZones(message)
        case MessageNumber.event: return readTimer(message)
        default: return
        }
        isEmpty = false
    }

    /// Event 0 is the timer: type 0 starts it, types 1 and 4 stop it. A pause lies between stop and start.
    private mutating func readTimer(_ message: FitMessage) {
        guard message.integer(0) == 0, let time = message.date, let type = message.integer(1) else { return }
        if type == 0 {
            if let stoppedAt, time > stoppedAt { result.pauses.append(DateInterval(start: stoppedAt, end: time)) }
            stoppedAt = nil
        } else if type == 1 || type == 4 {
            stoppedAt = stoppedAt ?? time
        }
    }

    private mutating func readZones(_ message: FitMessage) {
        guard let referred = message.integer(0) else { return }
        let value = HeartRateZones(
            upperLimits: message.integers(6).compactMap { $0 },
            times: message.integers(2).map { Double($0 ?? 0) / 1000 },
            maximumHeartRate: message.integer(11), restingHeartRate: message.integer(12),
            thresholdHeartRate: message.integer(13))
        guard !value.times.isEmpty else { return }
        zones.append((referred, message.integer(1) ?? 0, value))
    }

    private func session(_ message: FitMessage) -> ActivitySession {
        ActivitySession(
            sport: message.integer(5).map(Sport.init), subSport: message.integer(6), name: message.text(110),
            start: message.date(2), elapsedTime: message.number(7, scale: 1000),
            timerTime: message.number(8, scale: 1000), movingTime: message.number(59, scale: 1000),
            distance: message.number(9, scale: 100), ascent: message.integer(22), descent: message.integer(23),
            calories: message.integer(11), averageHeartRate: message.integer(16),
            maximumHeartRate: message.integer(17),
            averageSpeed: message.number(124, scale: 1000) ?? message.number(14, scale: 1000),
            maximumSpeed: message.number(125, scale: 1000) ?? message.number(15, scale: 1000),
            averageCadence: message.integer(18), averagePower: message.integer(20),
            minimumTemperature: message.integer(150), averageTemperature: message.integer(57),
            maximumTemperature: message.integer(58), aerobicTrainingEffect: message.number(24, scale: 10),
            anaerobicTrainingEffect: message.number(137, scale: 10),
            trainingLoad: message.number(168, scale: 65536), solarIntensity: message.number(204, scale: 100),
            bodyBatteryStart: message.integer(215), bodyBatteryEnd: message.integer(216),
            stressStart: message.number(189, scale: 100), stressEnd: message.number(190, scale: 100))
    }

    private func lap(_ message: FitMessage) -> Lap {
        Lap(
            start: message.date(2), elapsedTime: message.number(7, scale: 1000),
            timerTime: message.number(8, scale: 1000), distance: message.number(9, scale: 100),
            calories: message.integer(11), averageHeartRate: message.integer(15),
            maximumHeartRate: message.integer(16),
            averageSpeed: message.number(110, scale: 1000) ?? message.number(13, scale: 1000),
            ascent: message.integer(21), descent: message.integer(22))
    }

    func finished() -> Activity? {
        guard !isEmpty else { return nil }
        var result = result
        for i in result.sessions.indices {
            if result.sessions[i].name == nil, i < sportNames.count { result.sessions[i].name = sportNames[i] }
            result.sessions[i].heartRateZones = zones.first {
                $0.message == Int(MessageNumber.session) && $0.index == i
            }?.zones
        }
        return result
    }
}
