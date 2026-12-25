import GRDB

extension WatchStore {
    /// Whether the activity still goes by its recording's name: none has been given to it here. Told without reading
    /// the recording.
    public func hasOwnName(activity id: String) throws -> Bool {
        try database.read {
            try Bool.fetchOne($0, sql: "SELECT name IS NULL FROM edit WHERE activity = ?", arguments: [id]) ?? true
        }
    }
}
