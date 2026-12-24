import WatchLink

/// A workout's parts as one list of rows, which is how they are edited: a repeat is a row, the steps in it follow,
/// and a row closes it. What is dragged between the two is in the repeat. A repeat without steps goes.
public struct WorkoutOutline: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case step(Workout.Step, isRepeated: Bool)
        case repeating(times: Int)
        case end
    }

    public struct Row: Identifiable, Equatable, Sendable {
        /// Stays with the row wherever it is moved.
        public let id: Int
        public var content: Content
    }

    public private(set) var rows: [Row] = []
    private var nextID = 0

    public init(_ parts: [Workout.Part]) {
        for part in parts { append(part) }
    }

    public var parts: [Workout.Part] {
        var parts: [Workout.Part] = []
        var repeating: (times: Int, steps: [Workout.Step])?
        for row in rows {
            switch row.content {
            case .step(let step, _):
                if repeating == nil { parts.append(.step(step)) } else { repeating?.steps.append(step) }
            case .repeating(let times): repeating = (times, [])
            case .end:
                if let repeating, !repeating.steps.isEmpty {
                    parts.append(.repeated(times: repeating.times, steps: repeating.steps))
                }
                repeating = nil
            }
        }
        return parts
    }

    private var stepCount: Int { rows.count { $0.content != .end } }
    public var takesStep: Bool { stepCount < Workout.mostSteps }
    /// A repeat comes with two steps.
    public var takesRepeat: Bool { stepCount + 3 <= Workout.mostSteps }

    public mutating func addStep() {
        if takesStep { append(.step(Workout.Step(.go, .time(seconds: 300)))) }
    }

    public mutating func addRepeat() {
        guard takesRepeat else { return }
        append(.repeated(times: 2, steps: [Workout.Step(.go, .time(seconds: 180)),
                                           Workout.Step(.recover, .time(seconds: 120))]))
    }

    public mutating func set(_ id: Int, _ content: Content) {
        if let i = index(id) { rows[i].content = content }
    }

    /// A repeat goes with its steps.
    public mutating func remove(_ id: Int) {
        guard let i = index(id), rows[i].content != .end else { return }
        rows.removeSubrange(block(at: i))
        tidy()
    }

    /// Moves the row at `from` before the row now at `to`, as a list's drag says it. A repeat moves with its steps and
    /// never into another one.
    public mutating func move(from: Int, to: Int) {
        guard rows.indices.contains(from), (0...rows.count).contains(to), rows[from].content != .end else { return }
        let range = block(at: from)
        guard to < range.lowerBound || to > range.upperBound else { return }
        let moved = Array(rows[range])
        rows.removeSubrange(range)
        var place = to > from ? to - moved.count : to
        if moved.count > 1, let around = repeatAround(place) {
            place = to > from ? around.upperBound : around.lowerBound
        }
        rows.insert(contentsOf: moved, at: place)
        tidy()
    }

    private func index(_ id: Int) -> Int? { rows.firstIndex { $0.id == id } }

    /// The row, or the whole repeat that starts there.
    private func block(at i: Int) -> Range<Int> {
        guard case .repeating = rows[i].content, let end = rows[i...].firstIndex(where: { $0.content == .end }) else {
            return i..<i + 1
        }
        return i..<end + 1
    }

    /// The repeat that a row put at `place` would be inside.
    private func repeatAround(_ place: Int) -> Range<Int>? {
        for i in rows.indices where i < place {
            if case .repeating = rows[i].content, block(at: i).upperBound > place { return block(at: i) }
        }
        return nil
    }

    private mutating func append(_ part: Workout.Part) {
        func add(_ content: Content) {
            rows.append(Row(id: nextID, content: content))
            nextID += 1
        }
        switch part {
        case .step(let step): add(.step(step, isRepeated: false))
        case .repeated(let times, let steps):
            add(.repeating(times: times))
            for step in steps { add(.step(step, isRepeated: true)) }
            add(.end)
        }
    }

    private mutating func tidy() {
        var i = 0, isRepeated = false
        while i < rows.count {
            switch rows[i].content {
            case .repeating:
                if i + 1 < rows.count, rows[i + 1].content == .end {
                    rows.removeSubrange(i...i + 1)
                    continue
                }
                isRepeated = true
            case .end: isRepeated = false
            case .step(let step, _): rows[i].content = .step(step, isRepeated: isRepeated)
            }
            i += 1
        }
    }
}
