import Foundation
import WatchLink

/// Which points of a line to keep (Ramer, Douglas, Peucker), heights counted like the other two directions, so that
/// neither the line on the map nor the climb moves by more than a few metres.
enum Thinning {
    private struct Spot {
        var x, y, z: Double
    }

    /// Indices in order: the ends, those of `keeping`, and as few others as hold the line within `tolerance` metres.
    /// Never more than `most`: a line too long for that is held less closely.
    static func kept(_ points: [Route.Point], keeping: [Int], tolerance: Double, most: Int) -> [Int] {
        guard points.count > 2 else { return Array(points.indices) }
        let spots = spots(points)
        // How far the line would move without a point: by that they are chosen.
        var weight = [Double](repeating: 0, count: points.count)
        var spans = [(from: 0, to: points.count - 1, limit: Double.infinity)]
        while let (from, to, limit) = spans.popLast() {
            guard to - from > 1 else { continue }
            var far = (index: from + 1, metres: -1.0)
            for i in from + 1..<to {
                let metres = distance(spots[i], from: spots[from], to: spots[to])
                if metres > far.metres { far = (i, metres) }
            }
            guard far.metres > tolerance else { continue }
            // Never more than the span it was found in, so that taking the heaviest keeps the line's shape.
            let held = min(far.metres, limit)
            weight[far.index] = held
            spans.append((from, far.index, held))
            spans.append((far.index, to, held))
        }
        for index in keeping + [0, points.count - 1] { weight[index] = .infinity }
        var kept = weight.indices.filter { weight[$0] > 0 }
        if kept.count > most {
            let cut = kept.map { weight[$0] }.sorted(by: >)[most]
            kept = kept.filter { weight[$0] > cut }
        }
        return kept
    }

    /// Metres east, north and up of the first point, flat: good enough for the metres between neighbours.
    private static func spots(_ points: [Route.Point]) -> [Spot] {
        let first = points[0], metres = 111_195.0, narrowing = cos(first.latitude * .pi / 180)
        var height = points.lazy.compactMap(\.height).first ?? 0
        return points.map { point in
            var east = point.longitude - first.longitude
            if east > 180 { east -= 360 } else if east < -180 { east += 360 }
            height = point.height ?? height
            return Spot(x: east * narrowing * metres, y: (point.latitude - first.latitude) * metres, z: height)
        }
    }

    /// To the stretch between the two, not to the endless line: a route may go out and back.
    private static func distance(_ point: Spot, from a: Spot, to b: Spot) -> Double {
        let (dx, dy, dz) = (b.x - a.x, b.y - a.y, b.z - a.z)
        let (px, py, pz) = (point.x - a.x, point.y - a.y, point.z - a.z)
        let length = dx * dx + dy * dy + dz * dz
        let along = length > 0 ? min(1, max(0, (px * dx + py * dy + pz * dz) / length)) : 0
        let (x, y, z) = (px - along * dx, py - along * dy, pz - along * dz)
        return (x * x + y * y + z * z).squareRoot()
    }
}
