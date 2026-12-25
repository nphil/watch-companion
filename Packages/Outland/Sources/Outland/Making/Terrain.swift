/// The heights of a piece of land on a grid, put together from tiles, and the contour lines in it.
package struct Terrain {
    /// Points along a tile's edge.
    package static let side = 256

    private let width: Int, height: Int
    /// Metres, row by row. A border of one point repeats the outermost ones, so that lines reach the edge.
    private var heights: [Float]

    init(tilesAcross: Int, tilesDown: Int) {
        (width, height) = (tilesAcross * Self.side + 2, tilesDown * Self.side + 2)
        heights = [Float](repeating: 0, count: width * height)
    }

    /// The heights of one tile, from a picture of the open "terrarium" kind. Nil when it is something else.
    package static func heights(in picture: [UInt8]) -> [Float]? {
        guard let colours = colours(of: picture) else { return nil }
        return stride(from: 0, to: colours.count, by: 3).map { at in
            Float(Int(colours[at]) << 8 + Int(colours[at + 1]) - 32768) + Float(colours[at + 2]) / 256
        }
    }

    mutating func put(_ tile: [Float], column: Int, row: Int) {
        for y in 0..<Self.side {
            let line = (row * Self.side + y + 1) * width + column * Self.side + 1
            heights.replaceSubrange(line..<line + Self.side, with: tile[y * Self.side..<(y + 1) * Self.side])
        }
    }

    // MARK: Contour lines

    /// Every line whose height is a multiple of `step`, in units of a tile's edge. The higher ground is always on the same
    /// side. Rings shorter than `shortest` points of the grid are left out: bumps, not hills.
    mutating func contours(every step: Int, shortest: Double) -> [(height: Int, line: [Point])] {
        closeBorder()
        guard var (low, high) = heights.first.map({ ($0, $0) }) else { return [] }
        for value in heights {
            low = min(low, value)
            high = max(high, value)
        }
        var lines: [(Int, [Point])] = []
        // Where a line goes on from the edge of a cell it has reached: the edge to the right of a point, or below it.
        var next = [Int32](repeating: -1, count: width * height * 2), isReached = [Bool](repeating: false, count: next.count)
        let first = Int((low / Float(step)).rounded(.up)), last = Int((high / Float(step)).rounded(.down))
        for level in stride(from: first * step, through: last * step, by: step) {
            var starts: [Int32] = []
            connect(Float(level), &next, &isReached, &starts)
            // Lines from border to border first; what is left are rings.
            for isRing in [false, true] {
                for start in starts where next[Int(start)] >= 0 && (isRing || !isReached[Int(start)]) {
                    var line: [Point] = [], at = start
                    while at >= 0 {
                        line.append(crossing(Int(at), Float(level)))
                        let following = next[Int(at)]
                        next[Int(at)] = -1
                        isReached[Int(at)] = false
                        at = following
                        if at == start {
                            line.append(line[0])
                            break
                        }
                    }
                    let length = zip(line, line.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length } * Double(Self.side)
                    if length >= shortest || line.first != line.last && length > 4 { lines.append((level, line)) }
                }
            }
        }
        return lines
    }

    private mutating func closeBorder() {
        for y in 1..<height - 1 {
            heights[y * width] = heights[y * width + 1]
            heights[y * width + width - 1] = heights[y * width + width - 2]
        }
        for x in 0..<width {
            heights[x] = heights[width + x]
            heights[(height - 1) * width + x] = heights[(height - 2) * width + x]
        }
    }

    /// Goes through all cells between four points of the grid (marching squares).
    private func connect(_ level: Float, _ next: inout [Int32], _ isReached: inout [Bool], _ starts: inout [Int32]) {
        heights.withUnsafeBufferPointer { heights in
            for y in 0..<height - 1 {
                let line = y * width
                var before = (heights[line] >= level ? 1 : 0) | (heights[line + width] >= level ? 8 : 0)
                for x in 0..<width - 1 {
                    let at = line + x
                    let after = (heights[at + 1] >= level ? 2 : 0) | (heights[at + width + 1] >= level ? 4 : 0)
                    let corners = before | after
                    before = after >> 1 & 1 | (after & 4) << 1
                    if corners == 0 || corners == 15 { continue }
                    let top = Int32(at * 2), left = top + 1, right = top + 3, bottom = Int32((at + width) * 2)
                    func go(_ from: Int32, _ to: Int32) {
                        next[Int(from)] = to
                        isReached[Int(to)] = true
                        starts.append(from)
                    }
                    switch corners {
                    case 1: go(left, top)
                    case 2: go(top, right)
                    case 3: go(left, right)
                    case 4: go(right, bottom)
                    case 6: go(top, bottom)
                    case 7: go(left, bottom)
                    case 8: go(bottom, left)
                    case 9: go(bottom, top)
                    case 11: go(bottom, right)
                    case 12: go(right, left)
                    case 13: go(right, top)
                    case 14: go(top, left)
                    default:
                        // A saddle: its middle says which two corners belong together.
                        let middle = (heights[at] + heights[at + 1] + heights[at + width] + heights[at + width + 1]) / 4
                        switch (corners == 5, middle >= level) {
                        case (true, true): go(right, top); go(left, bottom)
                        case (true, false): go(left, top); go(right, bottom)
                        case (false, true): go(top, left); go(bottom, right)
                        case (false, false): go(top, right); go(bottom, left)
                        }
                    }
                }
            }
        }
    }

    /// Where the line crosses this edge.
    private func crossing(_ edge: Int, _ level: Float) -> Point {
        let at = edge / 2, isDown = edge % 2 == 1
        let from = heights[at], to = heights[at + (isDown ? width : 1)]
        let share = Double((level - from) / (to - from))
        // A height belongs to the middle of its point, and the border is one point wide.
        let x = Double(at % width) - 0.5 + (isDown ? 0 : share), y = Double(at / width) - 0.5 + (isDown ? share : 0)
        return Point(x, y) / Double(Self.side)
    }

    // MARK: Pictures

    /// Red, green and blue of a PNG of a tile's size, the plain kind that these tiles are.
    private static func colours(of picture: [UInt8]) -> [UInt8]? {
        func number(_ at: Int) -> Int { picture[at..<at + 4].reduce(0) { $0 << 8 | Int($1) } }
        guard picture.count > 33, picture.starts(with: [0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10]) else { return nil }
        var at = 8, packed: [UInt8] = [], channels = 0
        while at + 12 <= picture.count {
            let size = number(at), content = at + 8
            guard size <= picture.count - content - 4 else { return nil }
            switch picture[at + 4..<at + 8] {
            case let name where name.elementsEqual("IHDR".utf8):
                // 8 bits a channel, not interlaced.
                guard size == 13, number(content) == side, number(content + 4) == side, picture[content + 8] == 8,
                      picture[content + 12] == 0 else { return nil }
                channels = [2: 3, 6: 4][picture[content + 9]] ?? 0
            case let name where name.elementsEqual("IDAT".utf8): packed += picture[content..<content + size]
            default: break
            }
            at = content + size + 4
        }
        let line = side * channels
        guard channels > 0, var rows = Inflate.zlib(packed, size: (line + 1) * side) else { return nil }
        var colours = [UInt8](repeating: 0, count: side * side * 3)
        for y in 0..<side {
            // Each row says how it was written as the difference to what stands left of it and above.
            let start = y * (line + 1) + 1, way = rows[start - 1]
            guard way <= 4 else { return nil }
            for x in 0..<line where way > 0 {
                let left = x >= channels ? Int(rows[start + x - channels]) : 0
                let up = y > 0 ? Int(rows[start + x - line - 1]) : 0
                let corner = x >= channels && y > 0 ? Int(rows[start + x - line - 1 - channels]) : 0
                let guess = switch way {
                case 1: left
                case 2: up
                case 3: (left + up) / 2
                default: nearest(left, up, corner)
                }
                rows[start + x] &+= UInt8(guess)
            }
            for x in 0..<side {
                for channel in 0..<3 { colours[(y * side + x) * 3 + channel] = rows[start + x * channels + channel] }
            }
        }
        return colours
    }

    /// The one of the three that a slope through them would meet (Paeth).
    private static func nearest(_ left: Int, _ up: Int, _ corner: Int) -> Int {
        let slope = left + up - corner
        let (a, b, c) = (abs(slope - left), abs(slope - up), abs(slope - corner))
        return a <= b && a <= c ? left : b <= c ? up : corner
    }
}
