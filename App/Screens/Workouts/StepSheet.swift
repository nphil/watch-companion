import ScreenData
import SwiftUI
import WatchData
import WatchLink

/// One step of a workout: what kind it is, how long it goes and what to keep to.
struct StepSheet: View {
    @State var step: Workout.Step
    var sport: Sport
    var words: Words
    var done: (Workout.Step) -> Void
    @Environment(\.dismiss) private var dismiss

    private enum LengthKind { case time, distance, lap }
    private enum TargetKind { case free, zone, pace }

    /// A mile or a kilometre.
    private var unit: Double { words.isImperial ? 1609.344 : 1000 }
    /// What the wheel of a distance counts in.
    private var tick: Double { unit / 20 }

    var body: some View {
        NavigationStack {
            Form { rows.listRowBackground(Color.panel) }
                .scrollContentBackground(.hidden)
                .background(Color.ground)
                .navigationTitle("Step").navigationBarTitleDisplayMode(.inline)
                .toolbar { buttons }
        }
        .presentationDetents([.large])
        .settles("workout-step")
    }

    @ViewBuilder
    private var rows: some View {
        Picker("Kind", selection: $step.kind) {
            ForEach(Workout.Step.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        lengthSection
        targetSection
    }

    @ToolbarContentBuilder
    private var buttons: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
            Button("Done", role: .confirm) {
                done(step)
                dismiss()
            }
        }
    }

    // Cut small, with the types written out: in one piece Apple's compiler gives up on the wheels.

    // MARK: Length

    private var lengthSection: some View {
        Section("Length") {
            Picker("Length", selection: lengthKind) {
                Text("Time").tag(LengthKind.time)
                Text("Distance").tag(LengthKind.distance)
                Text("Lap button").tag(LengthKind.lap)
            }
            .pickerStyle(.segmented).labelsHidden()
            switch step.length {
            case .time(let seconds): timeWheels(seconds)
            case .distance(let metres): distanceWheel(metres)
            case .lap: EmptyView()
            }
        }
    }

    private var lengthKind: Binding<LengthKind> {
        Binding {
            switch step.length {
            case .time: .time
            case .distance: .distance
            case .lap: .lap
            }
        } set: { kind in
            switch kind {
            case .time: step.length = .time(seconds: 300)
            case .distance: step.length = .distance(metres: Int((unit / 2).rounded()))
            case .lap: step.length = .lap
            }
        }
    }

    private func timeWheels(_ seconds: Int) -> some View {
        let minutes = Binding(get: { seconds / 60 }, set: { setTime($0 * 60 + seconds % 60) })
        let rest = Binding(get: { seconds % 60 / 5 * 5 }, set: { setTime(seconds / 60 * 60 + $0) })
        let most: Int = max(180, seconds / 60)
        return HStack(spacing: 0) {
            wheel("Minutes", minutes, Array(0...most)) { "\($0) min" }
            wheel("Seconds", rest, Array(stride(from: 0, to: 60, by: 5))) { "\($0) s" }
        }
    }

    private func setTime(_ seconds: Int) { step.length = .time(seconds: max(seconds, 5)) }

    private func distanceWheel(_ metres: Int) -> some View {
        let now: Int = max(1, Int((Double(metres) / tick).rounded()))
        let ticks = Binding(get: { now }, set: { step.length = .distance(metres: Int((Double($0) * tick).rounded())) })
        return wheel("Distance", ticks, Array(1...max(1000, now))) { words.stepDistance(Double($0) * tick) }
    }

    // MARK: Target

    private var targetSection: some View {
        Section("Target") {
            Picker("Target", selection: targetKind) {
                Text("None").tag(TargetKind.free)
                Text("Zone").tag(TargetKind.zone)
                Text("Pace").tag(TargetKind.pace)
            }
            .pickerStyle(.segmented).labelsHidden()
            switch step.target {
            case .free: EmptyView()
            case .zone(let zone): zonePicker(zone)
            case .pace(let slow, let fast): paceWheels(slow, fast)
            }
        }
    }

    private var targetKind: Binding<TargetKind> {
        Binding {
            switch step.target {
            case .free: .free
            case .zone: .zone
            case .pace: .pace
            }
        } set: { kind in
            switch kind {
            case .free: step.target = .free
            case .zone: step.target = .zone(2)
            case .pace:
                // Around an easy pace of the sport, on the wheels' steps.
                let easy: Int = paceSeconds(sport.easySpeed)
                step.target = .pace(slow: unit / Double(easy + 15), fast: unit / Double(easy - 15))
            }
        }
    }

    private func zonePicker(_ zone: Int) -> some View {
        Picker("Zone", selection: Binding(get: { zone }, set: { step.target = .zone($0) })) {
            ForEach(1...5, id: \.self) { Text("\($0)").tag($0).accessibilityLabel("Zone \($0)") }
        }
        .pickerStyle(.segmented).labelsHidden()
    }

    /// Seconds a mile or a kilometre takes, on the wheels' steps of five.
    private func paceSeconds(_ speed: Double) -> Int {
        min(max(Int((unit / max(speed, 0.1) / 5).rounded()) * 5, 60), 1800)
    }

    private func paceWheels(_ slow: Double, _ fast: Double) -> some View {
        // Whichever is moved past the other takes it along.
        let from = Binding(get: { paceSeconds(slow) }, set: { seconds in
            let speed: Double = unit / Double(seconds)
            step.target = .pace(slow: speed, fast: max(fast, speed))
        })
        let to = Binding(get: { paceSeconds(fast) }, set: { seconds in
            let speed: Double = unit / Double(seconds)
            step.target = .pace(slow: min(slow, speed), fast: speed)
        })
        let paces = Array(stride(from: 60, through: 1800, by: 5))
        return HStack(spacing: 0) {
            wheel("From", from, paces) { words.pace(unit / Double($0)) }
            wheel("To", to, paces) { words.pace(unit / Double($0)) }
        }
    }

    private func wheel(_ title: String, _ selection: Binding<Int>, _ values: [Int],
                       name: @escaping (Int) -> String) -> some View {
        Picker(title, selection: selection) {
            ForEach(values, id: \.self) { Text(name($0)).tag($0) }
        }
        .pickerStyle(.wheel).labelsHidden().frame(height: 140).accessibilityLabel(title)
    }
}
