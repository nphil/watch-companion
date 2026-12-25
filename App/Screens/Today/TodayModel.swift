import Observation
import ScreenData

/// What Today shows. It reads again when data came, and further back when the clock is turned there.
@MainActor
@Observable
final class TodayModel {
    private(set) var ring = Ring()
    private(set) var vitals: [Vital] = []
    private(set) var training: TrainingPage?
    /// What a briefing is made of.
    private(set) var facts: Briefing.Facts?
    /// Goes up when the ring's data changed.
    private(set) var version = 0
    /// The store answered once, with data or without.
    @ObservationIgnored private(set) var isRead = false
    private(set) var measures = Ring().measures
    var measure = Measure.heart
    let time: RingTime

    @ObservationIgnored private var edition: Book.Edition?
    @ObservationIgnored private var isReading = false

    init(clock: any FrameClock) { time = RingTime(clock: clock) }

    func load(_ book: Book) async {
        let edition = book.edition, today = book.today, now = book.now, isSample = book.isSample
        guard edition != self.edition, !isReading else { return }
        // A clock tells the time before anything is read.
        if time.told == 0 { time.set(now...now, jumps: true) }
        isReading = true
        let old = edition.isSample == self.edition?.isSample ? ring : Ring()
        let around = old.range == nil || time.isLive ? nil : time.told
        let found = await book.read { pages in
            (try pages.ring(around: around, keeping: old, isNew: true), try pages.vitals(on: today), try pages.training(now: now),
             try Briefing.Facts(pages, now: now, isSample: isSample))
        }
        isReading = false
        if let found {
            take(found.0, jumps: old.range == nil)
            vitals = found.1
            training = found.2
            facts = found.3
        }
        self.edition = edition
        isRead = true
        if book.edition != edition { await load(book) }
    }

    /// Reads the weeks around the shown day before they are needed.
    func reachBack(_ book: Book) async {
        let around = time.told, old = ring
        guard !isReading, old.range != nil else { return }
        let edition = book.edition
        guard edition == self.edition,
              let found = await book.read({ try $0.ring(around: around, keeping: old, isNew: false) }),
              edition == self.edition, !isReading, found != ring else { return }
        take(found, jumps: false)
    }

    private func take(_ new: Ring, jumps: Bool) {
        if new != ring {
            ring = new
            measures = new.measures
            version += 1
        }
        if let range = new.range { time.set(range, jumps: jumps) }
    }

    var nextMeasure: Measure {
        measures[((measures.firstIndex(of: measure) ?? -1) + 1) % measures.count]
    }
}
