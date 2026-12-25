import Faces
import Foundation
import ScreenData

extension FaceValues {
    /// What only the phone knows, for the face on the watch. The home is asked only where the face shows a value of it.
    static func now(for shelf: FaceShelf) async -> FaceValues {
        // The calendar can take a moment.
        let next = await Task.detached { PhoneCalendar.next() }.value
        let home = shelf.holdsHome ? await HomeModel.shared.faceValues() : nil
        let words = shelf.holds("words") ? await Briefing.now()?.line : nil
        return FaceValues(event: next.map { Event(at: $0.minuteOfDay, name: $0.title) }, home: home ?? [], words: words)
    }
}

extension FaceData {
    /// What the app has of the watch up to `minute`, on its clock.
    init(_ pages: Pages, at minute: Double) throws {
        self.init()
        let ring = try pages.ring(around: nil, keeping: Ring(), isNew: true)
        let midnight = Double(Clock.day(of: minute)) * 1440
        if let heart = ring.value(.heart, at: minute) { pulse = Int(heart) }
        if let level = ring.value(.energy, at: minute) { energy = Int(level) }
        if let strain = ring.value(.stress, at: minute) { stress = Int(strain) }
        Self.fill(&history.pulse, ring, .heart, midnight, minute)
        Self.fill(&history.energy, ring, .energy, midnight, minute)
        Self.fill(&history.stress, ring, .stress, midnight, minute)
        if let today = ring.daySoFar(at: minute) {
            (steps, floors) = (today.steps, today.floors)
            distance = Double(today.steps) * 0.75
            if let burnt = today.calories { calories = burnt }
            if case .slept(let night) = today.night {
                sleep = Sleep(from: Int(Clock.ofDay(night.start)), to: Int(Clock.ofDay(night.end)))
            }
        }
        for step in stride(from: midnight, to: midnight + 1440, by: 5) {
            guard let edge = ring.sunEdge(at: step) else { continue }
            if edge.isRise { sunrise = Int(Clock.ofDay(edge.minute)) } else { sunset = Int(Clock.ofDay(edge.minute)) }
        }
        if let page = try pages.battery() {
            (battery, days) = (Int(page.now.percent), Double(max(0, page.daysLeft)))
        }
    }

    /// One reading every ten minutes; what the watch has not said keeps its likely value.
    private static func fill(_ history: inout [Double], _ ring: Ring, _ measure: Measure, _ midnight: Double, _ now: Double) {
        for slot in history.indices {
            let today = midnight + Double(slot) * 10 + 5
            // Later than now it is still yesterday's.
            let at = today <= now ? today : today - 1440
            if let value = ring.value(measure, at: at) { history[slot] = Double(value) }
        }
    }
}
