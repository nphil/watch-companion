import Foundation

/// The watch asks what is on the calendar. Answer it with `WatchConversation.answerCalendar`, without events too.
public struct CalendarRequest: Equatable, Sendable {
    /// The brand's own, to answer this request.
    public var id: Int
    public var from: Date
    public var to: Date
    public var maxEvents: Int
    /// The most UTF-8 bytes each text may have.
    public var titleBytes: Int
    public var placeBytes: Int
    public var notesBytes: Int

    public init(id: Int, from: Date, to: Date, maxEvents: Int, titleBytes: Int, placeBytes: Int, notesBytes: Int) {
        self.id = id
        self.from = from
        self.to = to
        self.maxEvents = maxEvents
        self.titleBytes = titleBytes
        self.placeBytes = placeBytes
        self.notesBytes = notesBytes
    }
}

public struct CalendarEvent: Equatable, Sendable {
    public var title: String
    public var place: String
    public var notes: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool

    public init(title: String, place: String = "", notes: String = "", start: Date, end: Date, isAllDay: Bool = false) {
        self.title = title
        self.place = place
        self.notes = notes
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
    }
}
