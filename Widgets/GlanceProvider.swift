import Glance
import ScreenData
import WidgetKit

struct GlanceEntry: TimelineEntry {
    var date: Date
    /// Nil without a watch.
    var glance: Glance?
    /// `date` on the watch's clock, which follows this iPhone's.
    var now: Double

    init(_ glance: Glance?, at date: Date) {
        (self.date, self.glance) = (date, glance)
        now = Clock.minute(Int(date.timeIntervalSince1970), offset: TimeZone.current.secondsFromGMT(for: date))
    }

    /// For iOS's list of widgets, before there is anything of one's own.
    static func example(at date: Date) -> GlanceEntry {
        var entry = GlanceEntry(nil, at: date)
        entry.glance = .example(now: entry.now)
        return entry
    }
}

/// Shows what the app left in the Keychain. The app says when that is new; for the hours until then there are pictures
/// in which the ring has turned on and old values stand with their time.
struct GlanceProvider: TimelineProvider {
    var kind: GlanceKind

    func placeholder(in context: Context) -> GlanceEntry { .example(at: .now) }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        Look.shared.reload()
        let kept = GlanceStore.read()
        completion(kept == nil && context.isPreview ? .example(at: .now) : GlanceEntry(kept, at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        Look.shared.reload()
        let first = GlanceEntry(GlanceStore.read(), at: .now)
        guard let glance = first.glance else { return completion(Timeline(entries: [first], policy: .never)) }
        let entries = glance.moments(kind, from: first.now).map { minute in
            GlanceEntry(glance, at: first.date + (minute - first.now) * 60)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}
