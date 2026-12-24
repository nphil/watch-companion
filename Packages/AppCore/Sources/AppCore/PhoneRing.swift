/// The watch looks for its phone: how this iPhone rings, and when the person is asked to let it ring on silent.
public enum PhoneRing {
    /// Whether iOS lets the app set alarms.
    public enum Permission: Sendable { case notAsked, allowed, refused }
    public enum Way: String, Sendable { case alarm, notification }
    /// Who ended it.
    public enum End: String, Sendable { case watch, time, person }

    /// Only an alarm sounds on silent and in a Focus. Without one there is the notification.
    public static func way(_ alarms: Permission) -> Way { alarms == .allowed ? .alarm : .notification }

    /// Once (iOS keeps the answer), only while the app is in front, and only after the watch has rung.
    public static func shouldAsk(_ alarms: Permission, hasRung: Bool, isInFront: Bool) -> Bool {
        alarms == .notAsked && hasRung && isInFront
    }

    /// How long to ring. A request without a length rings for half a minute.
    public static func seconds(_ wanted: Int) -> Int { wanted > 0 ? wanted : 30 }
}
