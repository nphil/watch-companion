import Foundation

public enum EKEntityType: Sendable { case event, reminder }

public enum EKAuthorizationStatus: Sendable { case notDetermined, restricted, denied, fullAccess, writeOnly }

open class EKEvent {
    public var title: String!
    public var location: String?
    public var notes: String?
    public var startDate: Date!
    public var endDate: Date!
    public var isAllDay = false
}

open class EKCalendar {}

open class EKEventStore {
    public init() {}
    public class func authorizationStatus(for entityType: EKEntityType) -> EKAuthorizationStatus { .notDetermined }
    public func requestFullAccessToEvents() async throws -> Bool { false }
    public func predicateForEvents(withStart startDate: Date, end endDate: Date, calendars: [EKCalendar]?) -> NSPredicate {
        NSPredicate(value: true)
    }
    public func events(matching predicate: NSPredicate) -> [EKEvent] { [] }
}
