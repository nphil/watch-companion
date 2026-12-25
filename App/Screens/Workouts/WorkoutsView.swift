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
            .background { Ground() }
            .navigationTitle("Workouts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { adding }
            .modifier(Answer(text: $model.answer))
            .settles("workouts", "workoutwords", when: model.items != nil)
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
        List {
            WorkoutWriter(book: book)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            ForEach(workouts) { saved in line(saved) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            if workouts.isEmpty && book.workoutWords.isEmpty {
                Text("No workouts").font(.head(20)).foregroundStyle(Color.ink2).allowsHitTesting(false)
            }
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

/// A workout in somebody's own words. What they come to stands below while they are written, and a touch keeps it.
private struct WorkoutWriter: View {
    var book: Book
    @FocusState private var isWriting: Bool

    var body: some View {
        @Bindable var book: Book = book
        let workout: Workout? = Workout(book.workoutWords)
        VStack(spacing: 6) {
            TextField("10 min warm up, 5 x 3 min hard, 2 min easy", text: $book.workoutWords, axis: .vertical)
                .lineLimit(1...4).focused($isWriting).submitLabel(.done)
                .padding(.horizontal, 16).padding(.vertical, 14)
                .background(Color.panel, in: .rect(cornerRadius: 20, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.edge) }
                .accessibilityLabel("Workout in your own words")
            if let workout {
                Button { keep(workout) } label: { WorkoutRow(workout: workout, words: book.words, isNew: true) }
                    .buttonStyle(PressStyle())
            }
        }
        .animation(.settle, value: workout != nil)
        .onChange(of: book.workoutWords) { _, words in
            // Return ends it and is no new line.
            guard words.contains("\n") else { return }
            book.workoutWords = words.replacing("\n", with: "")
            isWriting = false
            if let workout = Workout(book.workoutWords) { keep(workout) }
        }
    }

    private func keep(_ workout: Workout) {
        isWriting = false
        book.workoutWords = ""
        Task { await book.workouts.add(workout) }
    }
}

private struct WorkoutRow: View {
    var workout: Workout
    var words: Words
    /// Not kept yet.
    var isNew = false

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
            if isNew {
                Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Color.accent)
            } else {
                Chevron()
            }
        }
        .padding(.vertical, 6).frame(minHeight: 64).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
