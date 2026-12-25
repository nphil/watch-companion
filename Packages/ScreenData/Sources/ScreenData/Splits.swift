import Foundation
import WatchData

/// One mile, kilometre or lap.
public struct Split: Equatable, Sendable {
    public var number: Int
    /// Nil where nothing measures a way, as in a strength workout.
    public var metres: Double?
    /// Without pauses.
    public var seconds: Double
    /// Metres up.
    public var climb: Double?
    public var heart: Int?
    /// The last one, shorter than the others.
    public var isPartial = false

    /// Metres a second.
    public var speed: Double? { metres.flatMap { seconds > 0 ? $0 / seconds : nil } }
}

/// What the fastest split is, and how long a bar each one has.
public struct SplitBars: Equatable, Sendable {
    /// The fastest full one, by its number; nil with fewer than two to compare.
    public var fastest: Int?
    /// 0 to 1 for each split.
    public var lengths: [Double]

    public init(_ splits: [Split]) {
        // Faster is longer; where nothing has a way, longer in time is longer.
        let speeds = splits.map(\.speed)
        let bySpeed = speeds.contains { $0 != nil }
        let values = bySpeed ? speeds.map { $0 ?? 0 } : splits.map(\.seconds)
        let most = max(values.max() ?? 0, .leastNonzeroMagnitude)
        lengths = values.map { min(max($0 / most, 0.08), 1) }
        let full = splits.filter { !$0.isPartial && $0.speed != nil }
        fastest = bySpeed && full.count > 1 ? full.max { $0.speed! < $1.speed! }?.number : nil
    }
}

extension Split {
    /// The way cut every `unit` metres, from the points of the recording. Fewer than two are no splits.
    static func along(_ line: TrackLine, track: Track, unit: Double) -> [Split] {
        guard !line.metres.isEmpty, line.metres.last! > unit else { return [] }
        var splits: [Split] = []
        var climbed = 0.0, low: Double?, heartSum = 0.0, heartTime = 0.0
        var startSeconds = 0.0, startMetres = 0.0, next = unit
        var hasHeights = false

        func close(at seconds: Double, metres: Double, isPartial: Bool) {
            splits.append(Split(
                number: splits.count + 1, metres: metres - startMetres, seconds: seconds - startSeconds,
                climb: hasHeights ? climbed : nil,
                heart: heartTime > 0 ? Int((heartSum / heartTime).rounded()) : nil, isPartial: isPartial))
            (startSeconds, startMetres, climbed, heartSum, heartTime) = (seconds, metres, 0, 0, 0)
        }

        var moving = 0.0, metres = 0.0
        for i in line.metres.indices {
            let now = line.seconds[i] - line.paused[i], far = line.metres[i]
            if let heart = track.heartRate(at: i), i > 0 {
                let time = min(max(now - moving, 0), 30)
                heartSum += Double(heart) * time
                heartTime += time
            }
            if let height = track.altitude(at: i) {
                hasHeights = true
                // As a route counts it: less than three metres is the sensor's jitter.
                if let from = low {
                    if height > from + 3 { climbed += height - from; low = height }
                    else if height < from - 3 { low = height }
                } else {
                    low = height
                }
            }
            while far >= next {
                let share = far > metres ? (next - metres) / (far - metres) : 1
                close(at: moving + (now - moving) * share, metres: next, isPartial: false)
                next += unit
            }
            (moving, metres) = (now, far)
        }
        if metres - startMetres > max(unit * 0.01, 20) { close(at: moving, metres: metres, isPartial: true) }
        return splits.count > 1 ? splits : []
    }

    /// The watch's laps. Those it made by itself, every mile or kilometre, say nothing new beside the splits above:
    /// only laps the person pressed count. Without a way, every lap is a set or a length.
    static func laps(_ laps: [Lap], hasWay: Bool) -> [Split] {
        guard laps.count > 1 else { return [] }
        if hasWay {
            let isAutomatic = { (lap: Lap) -> Bool in
                guard let metres = lap.distance else { return false }
                return [1000, 1609.344].contains { abs(metres - $0) < $0 * 0.01 }
            }
            guard laps.filter({ !isAutomatic($0) }).count > 1 else { return [] }
        }
        return laps.enumerated().compactMap { number, lap in
            guard let seconds = lap.timerTime ?? lap.elapsedTime, seconds > 0 else { return nil }
            return Split(
                number: number + 1, metres: lap.distance.flatMap { $0 > 0 ? $0 : nil }, seconds: seconds,
                climb: lap.ascent.map(Double.init), heart: lap.averageHeartRate)
        }
    }
}
