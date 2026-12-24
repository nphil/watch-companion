/// The night as one soft line: the deeper the sleep, the lower it lies. It has a depth for every point of its width.
public struct NightCurve: Equatable, Sendable {
    /// 0 at the top, 1 at the bottom, evenly spread from falling asleep to waking.
    public let depths: [Double]

    /// `softness` is how far a change of stage reaches to each side, in points.
    public init(_ night: NightOfDay.Slept, width: Double, softness: Double) {
        let count = max(Int(width.rounded()), 1) + 1
        var line = [Double](repeating: SleepStage.light.depth, count: count)
        let scale = Double(count - 1) / max(night.end - night.start, 1)
        func put(_ depth: Double, _ from: Double, _ to: Double) {
            let first = max(Int(from.rounded()), 0), last = min(Int(to.rounded()), count - 1)
            if first <= last { for i in first...last { line[i] = depth } }
        }
        var awake: [(depth: Double, from: Double, to: Double)] = []
        for (i, part) in night.stages.enumerated() {
            let from = (part.start - night.start) * scale, to = (part.end - night.start) * scale
            let rest = Self.rest(around: i, in: night.stages)
            guard part.kind == .awake else {
                // A stretch too short to be read leans towards what is around it.
                let share = min(max((to - from) / Self.readable, 0.4), 1)
                put(rest + (part.kind.depth - rest) * share, from, to)
                continue
            }
            put(rest, from, to)
            let isShort = part.length < Self.shortAwake
            let half = max(to - from, isShort ? 7 : 15) / 2, middle = (from + to) / 2
            awake.append((isShort ? rest - Self.bump : part.kind.depth, middle - half, middle + half))
        }
        // Over the sleep beside it, or it would be too narrow to see.
        for part in awake { put(part.depth, part.from, part.to) }
        depths = Self.soften(line, by: softness)
    }

    /// The depth at a share of the width.
    public func depth(at share: Double) -> Double {
        depths[min(max(Int((share * Double(depths.count - 1)).rounded()), 0), depths.count - 1)]
    }

    /// Awake for less is a small bump and no colour, in minutes.
    static let shortAwake = 5.0
    static let bump = 0.13
    /// From this width on a stretch reaches the depth of its stage.
    private static let readable = 13.0

    /// The mean depth of the sleep before and after a stretch.
    private static func rest(around i: Int, in stages: [Stretch<SleepStage>]) -> Double {
        var sum = 0.0, count = 0.0
        for j in [i - 1, i + 1] where stages.indices.contains(j) && stages[j].kind != .awake {
            sum += stages[j].kind.depth
            count += 1
        }
        if count > 0 { return sum / count }
        return stages[i].kind == .awake ? SleepStage.light.depth : stages[i].kind.depth
    }

    /// Three passes of a running mean: round like a bell, and never beyond what went in.
    private static func soften(_ line: [Double], by softness: Double) -> [Double] {
        let reach = max(Int((softness / 1.5).rounded()), 1), last = line.count - 1
        var from = line, to = line
        for _ in 0..<3 {
            var sum = 0.0
            for i in -reach...reach { sum += from[min(max(i, 0), last)] }
            for i in 0...last {
                to[i] = sum / Double(2 * reach + 1)
                sum += from[min(i + reach + 1, last)] - from[max(i - reach, 0)]
            }
            swap(&from, &to)
        }
        return from
    }
}

extension SleepStage {
    /// How low a stretch lies in the graph, 0 to 1.
    public var depth: Double {
        switch self {
        case .awake: 0.22
        case .dreaming: 0.5
        case .light: 0.7
        case .deep: 0.96
        }
    }
}

/// A moment at which the colour of a stage is reached. Between two of them one colour runs into the other.
public struct NightTint: Equatable, Sendable {
    public var minute: Double
    public var stage: SleepStage
}

extension NightOfDay.Slept {
    /// The colours along the night. `softness` in minutes, to each side of a change; being awake for less than
    /// `leastAwake` keeps the colour of the sleep around it.
    public func tints(softness: Double, leastAwake: Double = 5) -> [NightTint] {
        var found: [NightTint] = []
        for part in stages where part.kind != .awake || part.length >= leastAwake {
            let inset = min(softness, part.length / 2)
            found.append(NightTint(minute: part.start + inset, stage: part.kind))
            if inset * 2 < part.length { found.append(NightTint(minute: part.end - inset, stage: part.kind)) }
        }
        return found.isEmpty ? [NightTint(minute: (start + end) / 2, stage: .light)] : found
    }
}

/// A night as the ring shows it: an arc whose colour alone tells the stages.
public struct RingNight: Equatable, Sendable {
    public var start: Double
    public var end: Double
    public var tints: [NightTint]

    /// Being awake shows from a quarter of an hour: less would be a speck among the bars.
    init(_ night: NightOfDay.Slept) {
        (start, end, tints) = (night.start, night.end, night.tints(softness: 14, leastAwake: 15))
    }

    /// Counted from another moment.
    func moved(to zero: Double) -> RingNight {
        var night = self
        night.start -= zero
        night.end -= zero
        for i in tints.indices { night.tints[i].minute -= zero }
        return night
    }
}
