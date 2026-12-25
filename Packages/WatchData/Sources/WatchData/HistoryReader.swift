import Foundation

/// One thing found in a maker's export of a person's past.
public enum HistoryFind: Equatable, Sendable {
    /// A recording as a watch wrote it, to be kept like one from the watch.
    case recording([UInt8])
    /// A name somebody gave the activity that began at this time (UTC seconds).
    case name(String, start: Int)
    /// A recording too large to be one.
    case tooLarge
    /// A part of the export that cannot be read.
    case damaged
}

/// How one brand's export of a person's history is read: an archive, often gigabytes, or a single recording.
public protocol HistoryReader: Sendable {
    /// Walks what is at `url`, newest first where it can tell, and hands on one thing at a time, with the share of the
    /// whole that is behind it (0 to 1): the archive is never in memory. `scratch` is an empty folder for what has to
    /// be unpacked to be read; it is the caller's to remove. What `found` throws, and `CancellationError` once the task
    /// is cancelled, end the walk.
    func walk(_ url: URL, scratch: URL, _ found: (HistoryFind, _ share: Double) throws -> Void) throws
    /// Whether a recording says something the app keeps.
    func holds(_ recording: [UInt8]) -> Bool
}
