import Foundation
import Observation
import ScreenData

/// What the map of all ways shows: which time, and which ways were touched.
@MainActor
@Observable
final class WaysModel {
    /// Where the map should go. Each new one moves it, also to land it shows already.
    struct Fit: Equatable {
        let id = UUID()
        var box: WaysPage.Box
    }

    /// Every load is one of its own: the map then draws anew.
    let id = UUID()
    let page: WaysPage
    /// The year the map is narrowed to, counted from the first.
    private(set) var year: Int?
    /// The month under the finger on the strip: what had been walked until then.
    private(set) var held: Int?
    /// Under the last touch, newest first.
    private(set) var touched: [WaysPage.Way] = []
    private(set) var fit: Fit?

    /// `old`: the one before new data came; the map then stays where it is, on the same year.
    init(_ page: WaysPage, after old: WaysModel? = nil) {
        self.page = page
        year = old?.year.flatMap { $0 < page.years ? $0 : nil }
        fit = old == nil ? page.home.map { Fit(box: $0) } : nil
    }

    /// The months whose ways are on the map.
    var shown: ClosedRange<Int> {
        let first = (year ?? 0) * 12
        let last = year.map { $0 * 12 + 11 } ?? max(page.months.count - 1, 0)
        return first...max(min(held ?? last, last), first)
    }

    func showAll() {
        fit = page.all.map { Fit(box: $0) }
    }

    /// `month` within the narrowed year when there is one. Nil lets go: all of it again.
    func hold(_ month: Int?) {
        let wanted: Int? = month.map { month in
            let range: ClosedRange<Int> = year.map { $0 * 12...$0 * 12 + 11 } ?? 0...max(page.months.count - 1, 0)
            return min(max(month, range.lowerBound), range.upperBound)
        }
        guard wanted != held else { return }
        (held, touched) = (wanted, [])
    }

    /// The same year again brings all back.
    func narrow(to year: Int?) {
        let wanted: Int? = year.flatMap { (0..<page.years).contains($0) && $0 != self.year ? $0 : nil }
        guard wanted != self.year else { return }
        (self.year, held, touched) = (wanted, nil, [])
    }

    /// A touch on the map: the ways under it. Beside all of them the card goes, and then the narrowed year.
    func touch(_ place: Place, within metres: Double) {
        let near = page.near(place, within: metres, months: shown)
        if near.isEmpty, touched.isEmpty { return narrow(to: nil) }
        touched = near
    }
}
