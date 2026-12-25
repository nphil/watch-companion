import SwiftUI

/// What a theme draws behind the clock (design/look/motifs.js draws the same). Quiet: seen when looked for, never in the way
/// of a word.
enum Motif: Sendable {
    case none, embers, sonar, aurora, grid, steam, halftone, pinstripe, rays, weave, stars, contour, fern, deco, peaks, dunes
    case grooves, bubbles, sunset, confetti, chips, gingham, scoops, lattice, seigaiha, arches, clouds, citrus, ripples, awning
    case damask, petals, rainbow
}

/// One theme's motif on a page, around a clock.
struct MotifDrawing {
    var theme: Theme
    var size: CGSize
    var clock: CGRect

    private var w: Double { size.width }
    private var h: Double { size.height }
    private var c: CGPoint { CGPoint(x: clock.midX, y: clock.midY) }
    private var r: Double { clock.width / 2 }
    private var quiet: Double { theme.isDark ? 0.085 : 0.1 }
    private var ink: Color { theme.color(theme.isDark ? .ink : .accent) }

    func draw(_ context: inout GraphicsContext) {
        guard theme.motif != .none else { return }
        context.drawLayer { layer in
            var pen = Pen(context: layer, ink: ink)
            pen.context.opacity = quiet
            paint(pen)
            // It fades towards the clock's middle, so that it frames and never crosses anything.
            layer.blendMode = .destinationOut
            let hole = Gradient(stops: [.init(color: .black.opacity(0.82), location: 0.48),
                                        .init(color: .black.opacity(0.74), location: 0.93), .init(color: .clear, location: 1)])
            layer.fill(Path(CGRect(origin: .zero, size: size)),
                       with: .radialGradient(hole, center: c, startRadius: 0, endRadius: r * 1.04))
        }
    }

    /// Draws with one colour at a time. A copy goes its own way.
    private struct Pen {
        var context: GraphicsContext
        var ink: Color
        var width = 1.0

        func opacity(_ value: Double) -> Pen { with { $0.context.opacity = min(value, 1) } }
        func fainter(_ share: Double) -> Pen { with { $0.context.opacity = min($0.context.opacity * share, 1) } }
        func ink(_ new: Color) -> Pen { with { $0.ink = new } }
        func width(_ new: Double) -> Pen { with { $0.width = new } }
        func at(_ x: Double, _ y: Double, turned angle: Double = 0, scaled: Double = 1) -> Pen {
            with {
                $0.context.translateBy(x: x, y: y)
                $0.context.rotate(by: .radians(angle))
                $0.context.scaleBy(x: scaled, y: scaled)
            }
        }
        private func with(_ change: (inout Pen) -> Void) -> Pen {
            var copy = self
            change(&copy)
            return copy
        }

        func fill(_ path: Path) { context.fill(path, with: .color(ink)) }
        func stroke(_ path: Path) { context.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: width, lineCap: .round)) }
        func line(_ points: [CGPoint]) { stroke(Path { $0.addLines(points) }) }
        func disc(_ x: Double, _ y: Double, _ r: Double) {
            fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)))
        }
        func ring(_ x: Double, _ y: Double, _ r: Double, _ from: Double = 0, _ to: Double = 2 * .pi) {
            stroke(Path { $0.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: .radians(from), endAngle: .radians(to),
                                    clockwise: false) })
        }
    }

    /// The same numbers every time.
    private struct Dice {
        var seed: UInt32
        mutating func next() -> Double {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Double(seed) / 4_294_967_296
        }
    }

    // Written out type by type: in one piece Apple's compiler gives up on such sums.
    private func paint(_ pen: Pen) {
        switch theme.motif {
        case .none: break
        case .embers: embers(pen)
        case .sonar:
            for i in 0..<22 {
                pen.fainter(max(0.12, 1.5 - Double(i) * 0.07)).width(1.2).ring(c.x, c.y, r + 14 + Double(i) * 20)
            }
        case .aurora: aurora(pen)
        case .grid: grid(pen)
        case .steam: steam(pen)
        case .halftone: halftone(pen)
        case .pinstripe: for x in stride(from: 7.0, to: w, by: 14) { pen.line([CGPoint(x: x, y: 0), CGPoint(x: x, y: h)]) }
        case .rays: rays(pen.fainter(0.55))
        case .weave: weave(pen)
        case .stars: stars(pen)
        case .contour: contour(pen.width(1.1))
        case .fern: fern(pen.width(1.6))
        case .deco: deco(pen.width(1.1))
        case .peaks:
            for (o, tall, s) in [(0.57, 46.0, 2.2), (0.85, 40, 5.1), (1.17, 34, 0.7)] { ridge(pen, c.y + r * o, tall, s, false) }
        case .dunes:
            for (o, tall, s) in [(0.62, 26.0, 1.2), (0.9, 24, 3.4), (1.18, 20, 5.9)] { ridge(pen, c.y + r * o, tall, s, true) }
        case .grooves: grooves(pen)
        case .bubbles: bubbles(pen.width(1.4))
        case .sunset: sunset(pen)
        case .confetti:
            strew(pen.opacity(theme.isDark ? 0.42 : 0.5), 71, [.bar, .dot, .arc, .corner], [.accent, .energy, .sun, .heart])
        case .chips: strew(pen.opacity(0.62), 9, [.chip, .corner, .chip], [.spark])
        case .gingham:
            for x in stride(from: 0.0, to: w, by: 44) { pen.fill(Path(CGRect(x: x, y: 0, width: 22, height: h))) }
            for y in stride(from: 0.0, to: h, by: 44) { pen.fill(Path(CGRect(x: 0, y: y, width: w, height: 22))) }
        case .scoops:
            for (i, role) in [Theme.Role.heart, .energy, .sun, .accent, .stress].enumerated() {
                pen.opacity(0.13).ink(theme.color(role)).disc(w * (0.02 + Double(i) * 0.24), h * 0.985, w * 0.17)
            }
        case .lattice: lattice(pen.width(1.1))
        case .seigaiha: seigaiha(pen.width(1.5))
        case .arches: arches(pen.width(7))
        case .clouds: clouds(pen.opacity(0.62).ink(.white))
        case .citrus:
            for (x, y, size, role) in [(w * 0.99, h * 0.8, 62.0, Theme.Role.sun), (w * 0.02, h * 0.97, 74, .accent),
                                       (w * 0.03, h * 0.15, 40, .sun)] {
                slice(pen.opacity(0.24).ink(theme.color(role)).width(3), x, y, size)
            }
        case .ripples:
            for y in stride(from: 8.0, to: h, by: 24) {
                pen.width(5).line(stride(from: 0.0, through: w + 6, by: 6).map { CGPoint(x: $0, y: y + 6 * sin($0 / 21)) })
            }
        case .awning: for x in stride(from: 0.0, to: w, by: 52) { pen.fill(Path(CGRect(x: x, y: 0, width: 26, height: h))) }
        case .damask: damask(pen)
        case .petals:
            for i in 0..<18 {
                let leaf = CGRect(x: -24, y: -r * 1.5, width: 48, height: r * 0.68)
                pen.at(c.x, c.y, turned: Double(i) / 18 * 2 * .pi).fill(Path(ellipseIn: leaf))
            }
        case .rainbow: rainbow(pen.opacity(0.26).width(15))
        }
    }

    // MARK: One by one

    private func isOnClock(_ x: Double, _ y: Double, _ more: Double) -> Bool { hypot(x - c.x, y - c.y) < r + more }

    private func embers(_ pen: Pen) {
        var dice = Dice(seed: 5)
        for _ in 0..<120 {
            let x = dice.next() * w, y = h * (1 - pow(dice.next(), 1.5)), isBright = dice.next() < 0.5
            let glow = 1.6 + dice.next() * 5
            pen.fainter(glow).ink(theme.color(isBright ? .spark : .sun)).disc(x, y, 0.5 + dice.next() * 1.9)
        }
    }

    private func aurora(_ pen: Pen) {
        for (k, role) in [Theme.Role.accent, .spark, .energy, .accent].enumerated() {
            let k = Double(k), color = theme.color(role), from: Double = w * (0.02 + k * 0.27)
            var band: [CGPoint] = []
            for y in stride(from: 0.0, through: h, by: 8) { band.append(CGPoint(x: from + 26 * sin(y / 70 + k * 1.9), y: y)) }
            for y in stride(from: h, through: 0, by: -8) {
                band.append(CGPoint(x: from + w * 0.16 + 34 * sin(y / 88 + k * 1.4), y: y))
            }
            let light = Gradient(stops: [.init(color: color.opacity(0), location: 0),
                                         .init(color: color.opacity(0.47), location: 0.35),
                                         .init(color: color.opacity(0), location: 1)])
            pen.opacity(0.34).context.fill(Path { $0.addLines(band) }, with: .linearGradient(light, startPoint: .zero,
                                                                                             endPoint: CGPoint(x: 0, y: h)))
        }
    }

    private func grid(_ pen: Pen) {
        let top: Double = c.y + r * 0.34, pen = pen.ink(theme.color(.spark))
        for i in -16...16 { pen.line([CGPoint(x: c.x + Double(i) * 9, y: top), CGPoint(x: c.x + Double(i) * 90, y: h + 40)]) }
        var y = top, k = 0.0
        while y < h {
            pen.line([CGPoint(x: 0, y: y), CGPoint(x: w, y: y)])
            k += 1
            y += 4 + k * 5
        }
        pen.fainter(2.4).ink(theme.color(.accent)).line([CGPoint(x: 0, y: top), CGPoint(x: w, y: top)])
    }

    private func steam(_ pen: Pen) {
        for (x, side) in [(0.09, 1.0), (0.2, -1), (0.83, 1), (0.94, -1)] {
            let wisp = stride(from: h * 0.06, to: h * 0.98, by: 6).map { CGPoint(x: w * x + side * 13 * sin($0 / 46), y: $0) }
            pen.width(9).line(wisp)
        }
    }

    private func halftone(_ pen: Pen) {
        var y = 0.0, isOdd = false
        while y < h {
            for x in stride(from: isOdd ? 6.5 : 0.0, to: w + 13, by: 13) {
                let near: Double = max(0, 1 - hypot(w - x, y) / (w * 0.72)), far: Double = max(0, 1 - hypot(x, h - y) / (w * 0.6))
                if near + far > 0.04 { pen.disc(x, y, min(5.2, 5.4 * (near + far))) }
            }
            y += 11.18
            isOdd.toggle()
        }
    }

    private func rays(_ pen: Pen) {
        for i in stride(from: 0, to: 36, by: 2) {
            let from = Double(i) / 36 * 2 * .pi, to = from + 2 * .pi / 36
            pen.fill(Path { path in
                path.move(to: c)
                path.addLine(to: CGPoint(x: c.x + cos(from) * 900, y: c.y + sin(from) * 900))
                path.addLine(to: CGPoint(x: c.x + cos(to) * 900, y: c.y + sin(to) * 900))
            })
        }
    }

    private func weave(_ pen: Pen) {
        var path = Path()
        for row in 0..<Int(h / 10) + 1 {
            for column in 0..<Int(w / 10) + 1 where (row + column) % 4 < 2 {
                path.addRect(CGRect(x: Double(column) * 10 + 1, y: Double(row) * 10 + 1, width: 8, height: 8))
            }
        }
        pen.fill(path)
    }

    private func stars(_ pen: Pen) {
        var dice = Dice(seed: 12)
        for _ in 0..<150 {
            let glow = 1 + dice.next() * 7, isLoud = dice.next() < 0.2, x = dice.next() * w, y = dice.next() * h
            pen.fainter(glow).ink(theme.color(isLoud ? .spark : .ink)).disc(x, y, 0.4 + pow(dice.next(), 3) * 1.6)
        }
        let signs: [[(Double, Double)]] = [[(0.06, 0.3), (0.12, 0.2), (0.2, 0.24), (0.17, 0.34), (0.06, 0.3)],
                                           [(0.8, 0.86), (0.88, 0.8), (0.95, 0.88), (0.9, 0.96)]]
        for sign in signs {
            pen.fainter(2.2).line(sign.map { CGPoint(x: $0.0 * w, y: $0.1 * h) })
            for (x, y) in sign { pen.fainter(2.2).disc(x * w, y * h, 2) }
        }
    }

    private func contour(_ pen: Pen) {
        for (x, y, o, count) in [(0.02, 0.2, 1.0, 9), (1, 0.66, 4, 11), (0.16, 1.02, 7, 9)] {
            for k in 0..<count {
                let size = 12 + Double(k) * 17
                pen.line(stride(from: 0.0, through: 2 * .pi + 0.05, by: 0.05).map { a in
                    let wave: Double = 1 + 0.17 * sin(3 * a + o) + 0.1 * sin(5 * a + o * 2) + 0.05 * sin(9 * a - o)
                    return CGPoint(x: x * w + cos(a) * size * wave * 1.25, y: y * h + sin(a) * size * wave)
                })
            }
        }
    }

    private func fern(_ pen: Pen) {
        for (x, y, angle, size) in [(-6.0, h * 0.98, -1.12, 1.0), (w + 6, h * 0.98, -2.02, 1), (-6, h * 0.16, 0.18, 0.62),
                                    (w + 4, h * 0.5, 2.9, 0.55)] {
            let pen = pen.at(x, y, turned: angle, scaled: size)
            func stem(_ i: Int) -> CGPoint { CGPoint(x: Double(i) * 9, y: -Double(i * i) / 81 * 4) }
            pen.line((0..<24).map(stem))
            for i in 1..<23 {
                let long = 34 * (1 - Double(i) / 25)
                for side in [-1.0, 1] {
                    pen.at(stem(i).x, stem(i).y, turned: side * 0.95 - Double(i) * 0.03)
                        .fill(Path(ellipseIn: CGRect(x: 0, y: -3.1, width: long, height: 6.2)))
                }
            }
        }
    }

    /// Rows of something, every second one shifted by half.
    private func rows(_ across: Double, _ down: Double, _ body: (Double, Double) -> Void) {
        var y = 0.0, isOdd = false
        while y < h + across {
            for x in stride(from: isOdd ? 0.0 : across / 2, to: w + across, by: across) { body(x, y) }
            y += down
            isOdd.toggle()
        }
    }

    private func deco(_ pen: Pen) {
        rows(62, 31) { x, y in
            for size in [31, 24.8, 7.44] { pen.ring(x, y, size, .pi, 2 * .pi) }
            for i in 1..<8 {
                let a = Double.pi * (1 + Double(i) / 8)
                pen.line([CGPoint(x: x + cos(a) * 7.44, y: y + sin(a) * 7.44), CGPoint(x: x + cos(a) * 24.8, y: y + sin(a) * 24.8)])
            }
        }
    }

    /// One row of hills, filled to the bottom.
    private func ridge(_ pen: Pen, _ top: Double, _ tall: Double, _ seed: Double, _ isSmooth: Bool) {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: h))
        for x in stride(from: 0.0, through: w + 3, by: 3) {
            let u: Double = x / w * 4
            var y = 0.0
            for (i, often) in [0.9, 2.1, 3.7].enumerated() {
                let wave = sin(u * often + seed * (Double(i) + 1.7))
                y += (isSmooth ? wave : 1 - 2 * abs(wave)) / (Double(i) + 1.3)
            }
            path.addLine(to: CGPoint(x: x, y: top - y * tall))
        }
        path.addLine(to: CGPoint(x: w + 3, y: h))
        pen.fill(path)
    }

    private func grooves(_ pen: Pen) {
        for i in 0..<80 { pen.fainter(i % 9 == 0 ? 0.2 : 1.1).width(0.9).ring(c.x, c.y, r + 12 + Double(i) * 5.2) }
        for from in [-0.9, 2.2] {
            pen.fainter(1.3).fill(Path { path in
                path.move(to: c)
                path.addArc(center: c, radius: 700, startAngle: .radians(from), endAngle: .radians(from + 0.3), clockwise: false)
            })
        }
    }

    private func bubbles(_ pen: Pen) {
        var dice = Dice(seed: 33)
        for _ in 0..<74 {
            let size = 2 + pow(dice.next(), 2) * 17, x = dice.next() * w, y = dice.next() * h
            guard !isOnClock(x, y, 6) else { continue }
            pen.ring(x, y, size)
            if size > 7 { pen.ring(x, y, size * 0.68, -2.5, -1.7) }
        }
    }

    private func sunset(_ pen: Pen) {
        let size = r * 1.2, colors: [Color] = [theme.color(.sun), theme.color(.accent), theme.color(.spark)]
        var bands = Path()
        bands.addRect(CGRect(x: c.x - size, y: c.y - size, width: size * 2, height: size * 1.05))
        var y = size * 0.05
        while y < size {
            let cut = 2 + y / size * 13
            bands.addRect(CGRect(x: c.x - size, y: c.y + y + cut, width: size * 2, height: max(19 - cut, 0)))
            y += 19
        }
        var context = pen.opacity(theme.isDark ? 0.2 : 0.22).context
        context.clip(to: bands)
        context.fill(Path(ellipseIn: CGRect(x: c.x - size, y: c.y - size, width: size * 2, height: size * 2)),
                     with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: c.y - size),
                                           endPoint: CGPoint(x: 0, y: c.y + size)))
    }

    private enum Bit { case bar, dot, arc, corner, chip }

    /// Small things, none of them on the clock.
    private func strew(_ pen: Pen, _ seed: UInt32, _ kinds: [Bit], _ roles: [Theme.Role]) {
        var dice = Dice(seed: seed)
        for _ in 0..<90 {
            let x = dice.next() * w, y = dice.next() * h, angle = dice.next() * 2 * .pi, s = 3 + dice.next() * 5
            let kind = kinds[Int(dice.next() * Double(kinds.count))], role = roles[Int(dice.next() * Double(roles.count))]
            guard !isOnClock(x, y, 10) else { continue }
            let pen = pen.at(x, y, turned: angle).ink(theme.color(role)).width(2.6)
            switch kind {
            case .bar: pen.line([CGPoint(x: -s, y: 0), CGPoint(x: s, y: 0)])
            case .dot: pen.disc(0, 0, s * 0.42)
            case .arc: pen.ring(0, 0, s, 0, .pi)
            case .corner:
                pen.fill(Path {
                    $0.addLines([CGPoint(x: 0, y: -s * 0.8), CGPoint(x: s * 0.75, y: s * 0.55), CGPoint(x: -s * 0.75, y: s * 0.55)])
                })
            case .chip:
                pen.fill(Path(roundedRect: CGRect(x: -s * 0.6, y: -s * 0.4, width: s * 1.2, height: s * 0.8), cornerRadius: 2))
            }
        }
    }

    private func lattice(_ pen: Pen) {
        for x in stride(from: -h, to: w, by: 34) {
            pen.line([CGPoint(x: x, y: 0), CGPoint(x: x + h, y: h)])
            pen.line([CGPoint(x: x, y: h), CGPoint(x: x + h, y: 0)])
        }
        rows(34, 17) { x, y in
            for q in 0..<4 { pen.disc(x + cos(Double(q) * .pi / 2) * 4.4, y + sin(Double(q) * .pi / 2) * 4.4, 2.3) }
        }
    }

    private func seigaiha(_ pen: Pen) {
        rows(44, 11) { x, y in for size in [22, 15.84, 9.68] { pen.ring(x, y, size, .pi + 0.52, 2 * .pi - 0.52) } }
    }

    private func arches(_ pen: Pen) {
        for size in [31.68, 20.88, 10.08] {
            for x in stride(from: 26.0, to: w + 72, by: 72) {
                pen.stroke(Path { path in
                    path.move(to: CGPoint(x: x - size, y: h))
                    path.addLine(to: CGPoint(x: x - size, y: h - 74))
                    path.addArc(center: CGPoint(x: x, y: h - 74), radius: size, startAngle: .radians(.pi), endAngle: .zero,
                                clockwise: false)
                    path.addLine(to: CGPoint(x: x + size, y: h))
                })
            }
            for x in stride(from: -10.0, to: w + 72, by: 72) { pen.ring(x, 0, size, 0, .pi) }
        }
    }

    private func clouds(_ pen: Pen) {
        for (x, y, k) in [(0.1, 0.24, 1.0), (0.93, 0.55, 1.15), (0.1, 0.9, 1.1), (0.66, 0.02, 0.8), (0.84, 0.97, 0.75)] {
            var cloud = Path(roundedRect: CGRect(x: -40, y: 2, width: 82, height: 17), cornerRadius: 8)
            for (dx, dy, size) in [(-26.0, 4.0, 15.0), (-8, -6, 21), (14, -1, 17), (30, 6, 12)] {
                cloud.addEllipse(in: CGRect(x: dx - size, y: dy - size, width: size * 2, height: size * 2))
            }
            pen.at(x * w, y * h, scaled: k).fill(cloud)
        }
    }

    private func slice(_ pen: Pen, _ x: Double, _ y: Double, _ size: Double) {
        pen.ring(x, y, size)
        pen.ring(x, y, size * 0.88)
        for i in 0..<10 {
            let from = Double(i) / 10 * 2 * .pi + 0.2, to = from + 2 * .pi / 10 * 0.84, middle = (from + to) / 2
            pen.fill(Path { path in
                path.move(to: CGPoint(x: x + cos(middle) * size * 0.1, y: y + sin(middle) * size * 0.1))
                path.addArc(center: CGPoint(x: x, y: y), radius: size * 0.8, startAngle: .radians(from), endAngle: .radians(to),
                            clockwise: false)
            })
        }
    }

    private func damask(_ pen: Pen) {
        let leaf = Path { path in
            path.move(to: CGPoint(x: 0, y: -3))
            path.addCurve(to: CGPoint(x: 0, y: -18), control1: CGPoint(x: 7, y: -7), control2: CGPoint(x: 5, y: -15))
            path.addCurve(to: CGPoint(x: 0, y: -3), control1: CGPoint(x: -5, y: -15), control2: CGPoint(x: -7, y: -7))
        }
        var flower = Path(ellipseIn: CGRect(x: -1.8, y: -1.8, width: 3.6, height: 3.6))
        for q in 0..<4 { flower.addPath(leaf, transform: CGAffineTransform(rotationAngle: Double(q) * .pi / 2)) }
        rows(46, 23) { x, y in pen.at(x, y).fill(flower) }
    }

    private func rainbow(_ pen: Pen) {
        for (i, role) in [Theme.Role.heart, .accent, .stress, .sun, .energy].enumerated() {
            let o = Double(i) * 16, pen = pen.ink(theme.color(role))
            pen.stroke(Path { path in
                path.move(to: CGPoint(x: -20, y: h * 0.93 - o))
                path.addCurve(to: CGPoint(x: w * 0.4, y: h * 0.02 + o * 0.6 - 60), control1: CGPoint(x: w * 0.34, y: h * 0.93 - o),
                              control2: CGPoint(x: w * 0.02 + o * 0.4, y: h * 0.3))
            })
            pen.stroke(Path { path in
                path.move(to: CGPoint(x: w + 20, y: h * 0.5 + o))
                path.addCurve(to: CGPoint(x: w * 0.62, y: h + 20 + o * 0.5), control1: CGPoint(x: w * 0.92, y: h * 0.56 + o),
                              control2: CGPoint(x: w * 0.94, y: h * 0.8 + o))
            })
        }
    }
}
