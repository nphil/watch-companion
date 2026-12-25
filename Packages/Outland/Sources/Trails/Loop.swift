import Foundation
import Outland
import WatchLink

/// Where round trips come from: the open map (`TrailFinder`), or made-up ones to look around with.
public protocol LoopSource: Sendable {
    /// Round trips of about that length that begin at a car park or a trailhead near a place: what was found so far, again
    /// and again until all is there, the best first. It fails with an `AreaError`.
    func loops(near place: MapPlace, metres: ClosedRange<Double>) -> AsyncThrowingStream<[Loop], any Error>
}

/// A round trip, put together from one trail or several.
public struct Loop: Identifiable, Equatable, Sendable {
    /// The same in every search, as long as the open map stays the same there.
    public let id: String
    /// From its start around to its start, both among its points.
    public let line: [MapPlace]
    /// Along the line.
    public let metres: Double
    /// The trails that make up most of it, in the order they are walked. Empty where none has a name.
    public let trails: [String]
    /// Metres of it on roads.
    public let roads: Double
    /// Metres walked a second time: from the start to the round, and back.
    public let repeated: Double

    public var start: MapPlace { line[0] }

    /// `line`: three points at least.
    public init(id: String, line: [MapPlace], trails: [String], roads: Double = 0, repeated: Double = 0) {
        (self.id, self.line, self.trails, self.roads, self.repeated) = (id, line, trails, roads, repeated)
        metres = line.distances().last ?? 0
    }
}

extension TrailFinder: LoopSource {
    public func loops(near place: MapPlace, metres: ClosedRange<Double>) -> AsyncThrowingStream<[Loop], any Error> {
        AsyncThrowingStream { listener in
            let task = Task { [wayFinder] in
                do {
                    try await Rounds.find(near: place, metres, over: wayFinder) { listener.yield($0) }
                    listener.finish()
                } catch {
                    listener.finish(throwing: error)
                }
            }
            listener.onTermination = { _ in task.cancel() }
        }
    }
}
