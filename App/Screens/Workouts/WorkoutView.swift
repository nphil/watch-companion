import AppCore
import ScreenData
import SwiftUI
import WatchLink

/// One workout: its shape, its name, what it adds up to, the one button that puts it on the watch, and its steps,
/// which are changed here.
struct WorkoutView: View {
    var book: Book
    var id: String
    /// The steps as the list shows and drags them.
    @State private var outline = WorkoutOutline([])
    @State private var editing: Edited?

    /// The step whose sheet is open.
    private struct Edited: Identifiable {
        var id: Int
        var step: Workout.Step
        var isRepeated: Bool
    }

    private var saved: SavedWorkout? { book.workouts.item(id) }

    var body: some View {
        List {
            if let workout = saved?.workout {
                header(workout)
                steps(workout)
                adding
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .background(Color.ground)
        .fadesUnderBar()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { more }
        .sheet(item: $editing) { edited in sheet(edited) }
        .onChange(of: saved?.workout.parts, initial: true) { follow() }
        .settles("workout", when: !outline.rows.isEmpty)
    }

    private func follow() {
        guard let parts = saved?.workout.parts, parts != outline.parts else { return }
        outline = WorkoutOutline(parts)
        // For the pictures.
        if Show.asked.page == "workout-step" {
            editing = outline.rows.lazy.compactMap { row -> Edited? in
                guard case .step(let step, let isRepeated) = row.content, step.target != .free else { return nil }
                return Edited(id: row.id, step: step, isRepeated: isRepeated)
            }.first
        }
    }

    private func change(_ body: (inout WorkoutOutline) -> Void) {
        guard var workout = saved?.workout else { return }
        body(&outline)
        workout.parts = outline.parts
        book.workouts.edit(id, workout)
    }

    // MARK: The top

    private func header(_ workout: Workout) -> some View {
        VStack(spacing: 0) {
            ShapePicture(bars: workout.bars).frame(height: 110).padding(16).panel()
            NameField(current: workout.name) { rename($0) }.padding(.top, 18)
            if !workout.parts.isEmpty {
                figures(workout).padding(.top, 20)
                if book.takesWorkouts {
                    SendButton(model: book.workouts, id: id, isConnected: book.watch.isConnected).padding(.top, 22)
                }
            }
        }
        .padding(.bottom, 16)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 0, trailing: 16))
    }

    private func rename(_ name: String) {
        guard var workout = saved?.workout else { return }
        workout.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        book.workouts.edit(id, workout)
    }

    @ViewBuilder
    private func figures(_ workout: Workout) -> some View {
        let time: Workout.Total? = workout.time, far: Workout.Total? = workout.distance
        if time != nil || far != nil {
            HStack(alignment: .top, spacing: 8) {
                if let time {
                    NamedFigure(value: book.words.estimate(time, book.words.length(time.value / 60)), name: "Time")
                }
                if let far {
                    NamedFigure(value: book.words.estimate(far, book.words.distance(far.value)), name: "Distance")
                }
            }
            .titleSize()
        }
    }

    // MARK: The steps

    private func steps(_ workout: Workout) -> some View {
        ForEach(outline.rows) { row in
            line(row, workout)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                .moveDisabled(row.content == .end)
                .deleteDisabled(row.content == .end)
        }
        .onMove { from, to in
            if let from = from.first { change { $0.move(from: from, to: to) } }
        }
        .onDelete { offsets in
            let ids = offsets.map { outline.rows[$0].id }
            change { outline in ids.forEach { outline.remove($0) } }
        }
    }

    @ViewBuilder
    private func line(_ row: WorkoutOutline.Row, _ workout: Workout) -> some View {
        switch row.content {
        case .step(let step, let isRepeated):
            Button { editing = Edited(id: row.id, step: step, isRepeated: isRepeated) } label: {
                StepRow(step: step, effort: workout.effort(of: step), words: book.words)
                    .padding(.leading, isRepeated ? 28 : 0)
            }
            .buttonStyle(PressStyle())
        case .repeating(let times):
            repeatRow(row.id, times)
        case .end:
            // What is below this line is not repeated.
            Hairline().padding(.leading, 28).padding(.vertical, 6).accessibilityHidden(true)
        }
    }

    private func repeatRow(_ row: Int, _ times: Int) -> some View {
        let value = Binding(get: { times }, set: { new in change { $0.set(row, .repeating(times: new)) } })
        return HStack(spacing: 12) {
            Text("Repeat").font(.body.weight(.semibold)).foregroundStyle(Color.ink)
            Spacer(minLength: 0)
            Text("\(times)x").foregroundStyle(Color.ink).monospacedDigit().accessibilityHidden(true)
            Stepper("Repeat times", value: value, in: Workout.times).labelsHidden()
                .accessibilityValue("\(times)")
        }
        .frame(minHeight: 56)
    }

    private var adding: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { addStep; addRepeat }
            VStack(spacing: 10) { addStep; addRepeat }
        }
        .padding(.top, 14).padding(.bottom, 24)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var addStep: some View {
        addButton("Add step", isOff: !outline.takesStep) { change { $0.addStep() } }
    }

    private var addRepeat: some View {
        addButton("Add repeat", isOff: !outline.takesRepeat) { change { $0.addRepeat() } }
    }

    private func addButton(_ title: String, isOff: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "plus").font(.body.weight(.semibold)).lineLimit(1)
                .foregroundStyle(isOff ? Color.ink3 : .accent)
                .frame(maxWidth: .infinity, minHeight: 50).background(Color.raised, in: .capsule)
        }
        .buttonStyle(PressStyle()).disabled(isOff)
    }

    // MARK: The sheet and the menu

    private func sheet(_ edited: Edited) -> some View {
        StepSheet(step: edited.step, sport: saved?.workout.sport ?? .running, words: book.words) { step in
            change { $0.set(edited.id, .step(step, isRepeated: edited.isRepeated)) }
        }
    }

    @ToolbarContentBuilder
    private var more: some ToolbarContent {
        if let workout = saved?.workout {
            let sport: WorkoutSport = .of(workout.sport)
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    sportPicker(sport)
                    if book.takesWorkouts { SendAgain(model: book.workouts, id: id) }
                } label: {
                    Image(systemName: sport.symbol)
                }
                .accessibilityLabel("Sport").accessibilityValue(sport.name)
            }
        }
    }

    private func sportPicker(_ sport: WorkoutSport) -> some View {
        let chosen = Binding(get: { sport.sport }, set: { new in
            guard var workout = saved?.workout else { return }
            workout.sport = new
            book.workouts.edit(id, workout)
        })
        return Picker("Sport", selection: chosen) {
            ForEach(WorkoutSport.all) { Label($0.name, systemImage: $0.symbol).tag($0.sport) }
        }
        .pickerStyle(.inline)
    }
}

private struct StepRow: View {
    var step: Workout.Step
    var effort: Int
    var words: Words

    var body: some View {
        HStack(spacing: 14) {
            Capsule().fill(Color.effort(effort)).frame(width: 4, height: 34).accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    names
                    Spacer(minLength: 0)
                    length
                }
                VStack(alignment: .leading, spacing: 2) { names; length }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 8).frame(minHeight: 56).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(step.kind.title).foregroundStyle(Color.ink)
            if let target = words.target(step.target) {
                Text(target).font(.subheadline).foregroundStyle(Color.ink2).monospacedDigit()
            }
        }
    }

    private var length: some View {
        Text(words.length(step.length)).fontWeight(.semibold).foregroundStyle(Color.ink).monospacedDigit()
    }
}
