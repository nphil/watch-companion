import Foundation
import WatchLink

/// The watch's question for calendar events (service 1, field 1) and its answer (field 2).
enum CalendarMessage {
    /// More than the watch ever asks for, should it name no number.
    private static let mostEvents = 100

    /// `request` is the watch's whole message; nil when it asks for something else.
    static func request(_ request: Fields, id: UInt16) -> CalendarRequest? {
        guard let ask = request[1]?[1], let from = ask.number(1), let to = ask.number(2) else { return nil }
        let bytes = { (field: Int) in ask.integer(field) ?? Int.max }
        return CalendarRequest(id: Int(id), from: Date(timeIntervalSince1970: Double(from)),
                               to: Date(timeIntervalSince1970: Double(to)),
                               maxEvents: ask.integer(14) ?? mostEvents, titleBytes: bytes(11), placeBytes: bytes(12),
                               notesBytes: bytes(13))
    }

    static func answer(_ events: [CalendarEvent], to request: CalendarRequest) -> Fields {
        guard request.from <= request.to else {
            return Fields().with(1, Fields().with(2, Fields().with(1, 2)))  // wrong dates
        }
        var answer = Fields().with(1, 1)
        for event in events.sorted(by: { $0.start < $1.start }).prefix(max(0, min(request.maxEvents, mostEvents))) {
            var fields = Fields().with(2, cut(event.title, to: request.titleBytes))
            let (place, notes) = (cut(event.place, to: request.placeBytes), cut(event.notes, to: request.notesBytes))
            if !place.isEmpty { fields = fields.with(3, place) }
            if !notes.isEmpty { fields = fields.with(4, notes) }
            fields = fields.with(5, seconds(event.start)).with(6, seconds(event.end))
            if event.isAllDay { fields = fields.with(7, 1) }
            answer = answer.with(2, fields)
        }
        return Fields().with(1, Fields().with(2, answer))
    }

    /// The longest start of `text` with at most `bytes` UTF-8 bytes that breaks no character.
    static func cut(_ text: String, to bytes: Int) -> String {
        guard text.utf8.count > bytes else { return text }
        var left = bytes
        return String(text.prefix {
            left -= $0.utf8.count
            return left >= 0
        })
    }

    private static func seconds(_ date: Date) -> UInt64 { UInt64(max(0, date.timeIntervalSince1970)) }
}
