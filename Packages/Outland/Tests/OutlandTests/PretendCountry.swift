import Foundation
@testable import Outland
@testable import Trails
import WatchLink

// A made-up country around 45 north, 10 east.

/// The same country in the middle of the United States, where there are official trails, too.
let america = -100.0

struct MadeUpWay {
    var values: [String: String]
    /// Metres to the east and the north.
    var line: [(Double, Double)]
    var layer = "transportation_name"
}

func path(_ name: String, _ line: [(Double, Double)], _ more: [String: String] = [:]) -> MadeUpWay {
    MadeUpWay(values: ["class": "path", "subclass": "path", "name": name].merging(more) { $1 }, line: line)
}

/// A way without a name.
func way(_ kind: String, _ line: [(Double, Double)], _ more: [String: String] = [:]) -> MadeUpWay {
    MadeUpWay(values: ["class": kind].merging(more) { $1 }, line: line, layer: "transportation")
}

/// A trail in both layers of the tiles that know of it.
func trail(_ line: [(Double, Double)], _ name: String = "Some Trail") -> [MadeUpWay] { [way("path", line), path(name, line)] }

/// Every tile shows whole lines, as far as they touch it; the finder has to cut them.
func country(_ ways: [MadeUpWay], parking: (Double, Double)? = nil, height: (@Sendable (Point) -> Double)? = nil,
             at longitude: Double = 10, official: [Agency] = [], page: Int = 2000) -> PretendMaps {
    let lines = ways.map { way in (way.values, way.line.map { place($0.0, $0.1, at: longitude).point / OpenMap.edge }, way.layer) }
    let parking = parking.map { place($0.0, $0.1, at: longitude).point / OpenMap.edge }
    return PretendMaps(map: { tile in
        let corner = Point(Double(tile.x), Double(tile.y))
        var empty = MadeUpTile().place("place", ["class": "hamlet", "name": "Nowhere"], [2100, 2000])
        if let parking, all(parking .>= corner), all(parking .< corner + 1) {
            let at = (parking - corner) * 4096
            empty = empty.place("poi", ["class": "parking"], [Int(at.x), Int(at.y)])
        }
        return lines.reduce(empty) { made, way in
            let parts = zip(way.1, way.1.dropFirst()).filter { from, to in
                all(pointwiseMax(from, to) .>= corner - 0.02) && all(pointwiseMin(from, to) .<= corner + 1.02)
            }
            return parts.reduce(made) { made, part in
                // Within what a tile may hold, whatever the length of the segment.
                let pieces = cut([part.0, part.1], into: Rectangle(z: 14, x: tile.x - 1, y: tile.y - 1, width: 3, height: 3), edge: 1)
                return pieces.reduce(made) { made, piece in
                    let own = Point(Double(tile.x - 1 + piece.tile % 3), Double(tile.y - 1 + piece.tile / 3)) - corner
                    return piece.pieces.reduce(made) { made, line in
                        made.line(way.2, way.0, line.map {
                            let at = (($0 + own) * 4096).rounded(.toNearestOrAwayFromZero)
                            return [Int(at.x), Int(at.y)]
                        })
                    }
                }
            }
        }.bytes
    }, height: height, official: service(official, page: page))
}

/// A trail as an agency has it, in metres to the east and the north of the made-up country in America.
struct Agency {
    var name: String
    var by = "U.S. Forest Service"
    var line: [(Double, Double)]
}

/// The service of the official trails: what touches the asked square, some at a time.
private func service(_ trails: [Agency], page: Int) -> @Sendable (URL) -> Data {
    let lines = trails.map { trail in trail.line.map { place($0.0, $0.1, at: america) } }
    return { url in
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
        let box = value("geometry").split(separator: ",").compactMap { Double($0) }, skip = Int(value("resultOffset")) ?? 0
        let touching = trails.indices.filter { index in
            zip(lines[index], lines[index].dropFirst()).contains { from, to in
                (0...200).contains { step in
                    let share = Double(step) / 200
                    let east = from.longitude + (to.longitude - from.longitude) * share, north = from.latitude + (to.latitude - from.latitude) * share
                    return box.count == 4 && east >= box[0] && north >= box[1] && east <= box[2] && north <= box[3]
                }
            }
        }
        let features: [[String: Any]] = touching.dropFirst(skip).prefix(page).map { index in
            ["attributes": ["objectid": index, "name": trails[index].name, "sourceoriginator": trails[index].by, "routetype": "Trail"],
             "geometry": ["paths": [lines[index].map { [$0.longitude, $0.latitude] }]]]
        }
        let answer: [String: Any] = ["features": features, "exceededTransferLimit": touching.count > skip + page]
        return (try? JSONSerialization.data(withJSONObject: answer)) ?? Data()
    }
}
