import AppCore
import ScreenData
import SwiftUI
import WatchLink

/// The workouts on this iPhone, newest first.
struct WorkoutsView: View {
    var book: Book
    var open: (String) -> Void

    var body: some View {
        @Bindable var model: ShelfModel<SavedWorkout> = book.workouts
        content
            .background(Color.ground)
            .navigationTitle("Workouts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { adding }
            .modifier(Answer(text: $model.answer))
            .settles("workouts", when: model.items != nil)
    }

    private var adding: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("New workout", systemImage: "plus") {
                Task { await book.workouts.add(.intervals) }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        let workouts: [SavedWorkout] = book.workouts.items ?? []
        if workouts.isEmpty {
            Text("No workouts").font(.head(20)).foregroundStyle(Color.ink2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(workouts) { saved in line(saved) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private func line(_ saved: SavedWorkout) -> some View {
        Button { open(saved.id) } label: { WorkoutRow(workout: saved.workout, words: book.words) }
            .buttonStyle(PressStyle())
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(Color.hair)
            .swipeActions {
                Button("Delete", role: .destructive) { book.workouts.delete(saved.id) }
            }
    }
}

private struct WorkoutRow: View {
    var workout: Workout
    var words: Words

    var body: some View {
        let sport: WorkoutSport = .of(workout.sport)
        HStack(spacing: 14) {
            ShapePicture(bars: workout.bars).padding(8).frame(width: 52, height: 52)
                .background(Color.raised, in: .rect(cornerRadius: 15, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.name).foregroundStyle(Color.ink)
                HStack(spacing: 6) {
                    Image(systemName: sport.symbol).accessibilityLabel(sport.name)
                    Text(words.total(workout)).monospacedDigit()
                }
                .font(.subheadline).foregroundStyle(Color.ink2)
            }
            Spacer(minLength: 8)
            Chevron()
        }
        .padding(.vertical, 6).frame(minHeight: 64).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
