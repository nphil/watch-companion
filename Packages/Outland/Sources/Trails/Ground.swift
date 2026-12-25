import Foundation
import Outland

/// The heights under trails, from the open terrain tiles (zoom 13, about 16 m from point to point).
actor Ground {
    private let tiles: TrailTiles
    /// The last few tiles, unpacked: 256 KB each.
    private var known: [Tile: [Float]] = [:]
    private var order: [Tile] = []
    private var profiles: [String: Task<TrailProfile, any Error>] = [:]

    /// Metres from one place looked at to the next. A trail and the route made of it have the same, or they would not agree
    /// about the climb.
    static let pace = 15.0
    private static let zoom = 13
    private static let edge = OpenMap.edge * Double(1 << (OpenMap.zoom - zoom))

    init(_ tiles: TrailTiles) { self.tiles = tiles }

    func profile(of trail: Trail) async throws -> TrailProfile {
        // One that has grown since is another one.
        let key = "\(trail.id) \(Int(trail.metres))"
        if let known = profiles[key] { return try await known.value }
        let task = Task {
            let line = trail.way.spaced(Self.pace), heights = try await heights(at: line.places)
            return TrailProfile(zip(line.at, heights).map { TrailProfile.Height(at: $0, metres: $1) })
        }
        profiles[key] = task
        do { return try await task.value } catch {
            profiles[key] = nil
            throw error
        }
    }

    /// Metres above the sea.
    func heights(at places: [MapPlace]) async throws -> [Double] {
        let points = places.map { $0.point / Self.edge }
        var own: [Tile: [Float]] = [:]
        try await withThrowingTaskGroup(of: (Tile, [Float]).self) { group in
            for tile in Set(points.map(Self.tile)) { group.addTask { try await (tile, self.heights(of: tile)) } }
            for try await (tile, heights) in group { own[tile] = heights }
        }
        return points.map { point in
            let tile = Self.tile(point), side = Terrain.side
            guard let heights = own[tile] else { return 0 }
            // A height belongs to the middle of its point.
            let at = (point - Point(Double(tile.x), Double(tile.y))) * Double(side) - 0.5
            let last = Double(side - 1), low = pointwiseMin(pointwiseMax(at.rounded(.down), Point(0, 0)), Point(last - 1, last - 1))
            let share = pointwiseMin(pointwiseMax(at - low, Point(0, 0)), Point(1, 1))
            let first = Int(low.y) * side + Int(low.x)
            func row(_ from: Int) -> Double { Double(heights[from]) * (1 - share.x) + Double(heights[from + 1]) * share.x }
            return row(first) * (1 - share.y) + row(first + side) * share.y
        }
    }

    private static func tile(_ point: Point) -> Tile { Tile(z: zoom, x: Int(point.x), y: Int(point.y)) }

    private func heights(of tile: Tile) async throws -> [Float] {
        if let heights = known[tile] { return heights }
        guard let heights = try await Terrain.heights(in: tiles.content(.heights, tile)) else { throw AreaError.unreachable }
        if known.updateValue(heights, forKey: tile) == nil { order.append(tile) }
        if order.count > 24 { known[order.removeFirst()] = nil }
        return heights
    }
}

extension [MapPlace] {
    /// The line with a point every so many metres or less, its own among them, and how far along each of them is.
    func spaced(_ metres: Double) -> (places: [MapPlace], at: [Double]) {
        guard let first else { return ([], []) }
        var places = [first], at = [0.0]
        let along = distances()
        for index in indices.dropFirst() {
            let from = self[index - 1], to = self[index], step = along[index] - along[index - 1]
            let parts = Swift.max(1, Int((step / metres).rounded(.up)))
            for part in 1...parts {
                let share = Double(part) / Double(parts)
                places.append(MapPlace(latitude: from.latitude + (to.latitude - from.latitude) * share,
                                       longitude: from.longitude + (to.longitude - from.longitude) * share))
                at.append(along[index - 1] + step * share)
            }
        }
        return (places, at)
    }
}
