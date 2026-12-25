import Foundation
import Outland

/// From this share on a trail counts as walked, and from the other as partly.
public enum WalkedShare {
    public static let whole = 0.8, partly = 0.25
    /// A trail's place counts when a track passes this near, in metres: tracks are thinned lines with up to 8 m error.
    static let reach = 25.0
}

/// The share of each trail that lies within about 25 m of any of the tracks, by the trail's id; trails none came near are
/// left out. Tracks may go there and back, leave gaps between them and be walked a hundred times: what counts is the
/// ground. Fast for a thousand tracks and hundreds of trails: the tracks mark the ground around them once, and each
/// place of a trail then asks only about itself.
public func walked(_ tracks: [[MapPlace]], among trails: [Trail]) -> [String: Double] {
    guard !tracks.isEmpty, let first = trails.first else { return [:] }
    let land = trails.dropFirst().reduce(first.box) { box, trail in
        TrailRegion(south: min(box.south, trail.box.south), west: min(box.west, trail.box.west),
                    north: max(box.north, trail.box.north), east: max(box.east, trail.box.east))
    }
    // Flat around the middle of the land searched: its sides are tens of kilometres at most.
    let up = 111_195.0, across = up * cos(land.middle.latitude * .pi / 180)
    let margin = WalkedShare.reach / up
    let south = land.south - margin, north = land.north + margin
    let west = land.west - WalkedShare.reach / across, east = land.east + WalkedShare.reach / across
    func flat(_ place: MapPlace) -> SIMD2<Double> { SIMD2((place.longitude - west) * across, (place.latitude - south) * up) }

    var trodden = Trodden()
    for track in tracks where !track.isEmpty {
        var before: MapPlace?
        for place in track {
            let from = before ?? place
            before = place
            // Neither end near the land and not across it.
            guard max(from.latitude, place.latitude) >= south, min(from.latitude, place.latitude) <= north,
                  max(from.longitude, place.longitude) >= west, min(from.longitude, place.longitude) <= east else { continue }
            let start = flat(from), way = flat(place) - start
            // Marks half the reach apart leave no notches to speak of.
            let steps = max(Int(((way * way).sum().squareRoot() * 2 / WalkedShare.reach).rounded(.up)), 1)
            for step in 0...steps { trodden.mark(start + way * (Double(step) / Double(steps))) }
        }
    }

    var shares: [String: Double] = [:]
    for trail in trails {
        var near = 0, all = 0
        var last = flat(trail.way[0])
        for place in trail.way.dropFirst() {
            let next = flat(place), way = next - last
            // Looked at every 10 m.
            let steps = way == .zero ? 0 : max(Int(((way * way).sum().squareRoot() / 10).rounded()), 1)
            for step in 0..<steps {
                all += 1
                if trodden.covers(last + way * ((Double(step) + 0.5) / Double(steps))) { near += 1 }
            }
            last = next
        }
        if near > 0 { shares[trail.id] = Double(near) / Double(all) }
    }
    return shares
}

/// The ground within reach of where somebody has been, a bit for each small square of it, however often they were there.
private struct Trodden {
    /// The side of a small square in metres: four of them are the reach.
    private static let side = WalkedShare.reach / 4
    /// Half the width, in squares, of each row of a disc as wide as the reach, from its middle row outwards.
    private static let disc = [4, 4, 4, 3, 2]

    /// Tiles of 64 by 64 squares, a word for each row: where each begins among the words.
    private var tiles: [SIMD2<Int>: Int] = [:]
    private var words: [UInt64] = []
    /// The tile asked for last and where it begins: marks and questions come one beside the other.
    private var tile = SIMD2<Int>(.min, .min)
    private var base: Int?
    private var marked = SIMD2<Int>(.min, .min)

    /// Everything within reach of the point.
    mutating func mark(_ point: SIMD2<Double>) {
        let middle = Self.square(point)
        guard middle != marked else { return }
        marked = middle
        for row in -4...4 {
            let half = Self.disc[abs(row)], y = middle.y + row, x = middle.x - half
            let bits: UInt64 = (1 << (2 * half + 1)) - 1, shift = x & 63
            set(bits << shift, in: SIMD2(x >> 6, y >> 6), row: y & 63)
            // The rest of the row is in the tile beside it.
            if shift > 63 - 2 * half { set(bits >> (64 - shift), in: SIMD2((x >> 6) + 1, y >> 6), row: y & 63) }
        }
    }

    mutating func covers(_ point: SIMD2<Double>) -> Bool {
        let square = Self.square(point)
        guard let base = begin(of: SIMD2(square.x >> 6, square.y >> 6)) else { return false }
        return words[base + (square.y & 63)] & (1 << (square.x & 63)) != 0
    }

    /// Where the words of a tile begin, if anything was marked in it.
    private mutating func begin(of other: SIMD2<Int>) -> Int? {
        if other != tile { (tile, base) = (other, tiles[other]) }
        return base
    }

    private mutating func set(_ bits: UInt64, in other: SIMD2<Int>, row: Int) {
        if let base = begin(of: other) { return words[base + row] |= bits }
        base = words.count
        tiles[other] = words.count
        words += repeatElement(0, count: 64)
        words[words.count - 64 + row] = bits
    }

    private static func square(_ point: SIMD2<Double>) -> SIMD2<Int> {
        SIMD2(Int((point.x / side).rounded(.down)), Int((point.y / side).rounded(.down)))
    }
}
