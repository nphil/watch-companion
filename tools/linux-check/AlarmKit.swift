@_exported import Foundation
import SwiftUI

// In Foundation on Apple's systems.
public struct LocalizedStringResource: ExpressibleByStringInterpolation, Sendable {
    public init(stringLiteral value: String) {}
}

public protocol AlarmMetadata: Codable, Hashable, Sendable {}

public struct AlarmPresentation: Sendable {
    public struct Alert: Sendable {
        public init(title: LocalizedStringResource) {}
    }
    public init(alert: Alert) {}
}

public struct AlarmAttributes<Metadata: AlarmMetadata>: Sendable {
    public init(presentation: AlarmPresentation, metadata: Metadata? = nil, tintColor: Color) {}
}

public struct Alarm: Identifiable, Sendable {
    public enum Schedule: Sendable { case fixed(Date) }
    public var id: UUID
}

public final class AlarmManager: @unchecked Sendable {
    public enum AuthorizationState: Sendable { case notDetermined, denied, authorized }
    public struct AlarmConfiguration<Metadata: AlarmMetadata>: Sendable {
        public static func alarm(schedule: Alarm.Schedule? = nil, attributes: AlarmAttributes<Metadata>) -> Self { Self() }
    }
    public static let shared = AlarmManager()
    public var alarmUpdates: AsyncStream<[Alarm]> { AsyncStream { $0.finish() } }
    public var authorizationState: AuthorizationState { .notDetermined }
    public var alarms: [Alarm] { get throws { [] } }
    public func requestAuthorization() async throws -> AuthorizationState { .denied }
    public func schedule<Metadata>(id: UUID, configuration: AlarmConfiguration<Metadata>) async throws -> Alarm {
        Alarm(id: id)
    }
    public func cancel(id: UUID) throws {}
    public func stop(id: UUID) throws {}
}
