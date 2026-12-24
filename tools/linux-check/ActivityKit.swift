@_exported import Foundation

public protocol ActivityAttributes: Decodable, Encodable, Sendable {
    associatedtype ContentState: Codable, Hashable, Sendable
}

public struct ActivityContent<State: Codable & Hashable & Sendable>: Sendable {
    public var state: State
    public var staleDate: Date?
    public init(state: State, staleDate: Date?) { (self.state, self.staleDate) = (state, staleDate) }
}

public struct ActivityUIDismissalPolicy: Sendable {
    public static let immediate = Self()
    public static func after(_ date: Date) -> Self { Self() }
}

public enum ActivityState: Sendable { case active, ended, dismissed, stale, pending }

public struct ActivityAuthorizationInfo {
    public init() {}
    public var areActivitiesEnabled: Bool { false }
}

public final class Activity<Attributes: ActivityAttributes> {
    public let id = ""
    public static var activities: [Activity] { [] }
    public let attributes: Attributes
    public var content: ActivityContent<Attributes.ContentState>
    public var activityState: ActivityState { .active }
    init(_ attributes: Attributes, _ content: ActivityContent<Attributes.ContentState>) {
        (self.attributes, self.content) = (attributes, content)
    }
    public static func request(attributes: Attributes, content: ActivityContent<Attributes.ContentState>) throws -> Activity {
        Activity(attributes, content)
    }
    public func update(_ content: ActivityContent<Attributes.ContentState>) async {}
    public func end(_ content: ActivityContent<Attributes.ContentState>?, dismissalPolicy: ActivityUIDismissalPolicy) async {}
}
