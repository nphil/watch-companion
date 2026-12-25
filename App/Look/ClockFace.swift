import ScreenData
import SwiftUI

/// The clocks to choose from (design/look/faces.js draws the same). One is its ticks, its numerals, its hands and how its bars
/// look; what the ring shows and how it turns is the same for all. Drawn around 0, 0, and the ring's radius is 100.
enum ClockFace: String, CaseIterable, Identifiable, Sendable {
    case atelier, studio, field, roma, deco, diver, pop, disco, wheel

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    var dial: Dial { Dial(isWheel: self == .wheel, bars: [.field, .deco, .diver, .pop, .disco].contains(self) ? 72 : 144) }

    /// The share of its place that a bar fills.
    var barWidth: Double {
        switch self {
        case .atelier: 0.46
        case .studio: 0.56
        case .field: 0.62
        case .roma: 0.36
        case .deco: 0.4
        case .diver: 0.66
        case .pop: 0.7
        case .disco: 0.74
        case .wheel: 0.52
        }
    }

    var hasRoundBars: Bool { self != .field && self != .deco }
    /// Its bars are made of so many lights.
    var lights: Int? { self == .disco ? 4 : nil }

    enum Mark { case line, corner, ball }
    var mark: Mark {
        switch self {
        case .field, .diver: .corner
        case .pop: .ball
        default: .line
        }
    }

    // MARK: Ticks and numerals

    func draw(_ context: inout GraphicsContext, _ theme: Theme) {
        let ink = theme.color(.ink)
        switch self {
        case .wheel: break
        case .atelier:
            ticks(context, 60, 73, 70, 0.55, theme.color(.ink3)) { $0 % 5 != 0 }
            ticks(context, 12, 73, 65, 0.8, ink)
            numerals(context, 13.5, 53) { _ in ink }
        case .studio:
            plate(context, theme)
            ticks(context, 60, 72, 68.4, 0.7, theme.color(.ink2)) { $0 % 5 != 0 }
            ticks(context, 12, 72, 65, 1.9, ink)
            numerals(context, 11.6, 54) { _ in ink }
        case .field:
            ticks(context, 60, 74, 70.6, 0.8, theme.color(.ink2)) { $0 % 5 != 0 }
            ticks(context, 12, 74, 68.5, 2.4, ink) { $0 != 0 }
            context.fill(corner((-5.2, -75), (5.2, -75), (0, -66)), with: .color(theme.color(.spark)))
            numerals(context, 19.5, 54.5) { _ in ink }
        case .roma: drawRoma(context, theme)
        case .deco: drawDeco(context, theme)
        case .diver: drawDiver(context, theme)
        case .pop: drawPop(context, theme)
        case .disco: drawDisco(context, theme)
        }
    }

    private func drawRoma(_ context: GraphicsContext, _ theme: Theme) {
        let ink = theme.color(.ink), quiet = theme.color(.ink2)
        for r in [73.5, 69.5] { context.stroke(Self.circle(r), with: .color(quiet), lineWidth: 0.5) }
        ticks(context, 60, 73.5, 69.5, 0.5, quiet) { $0 % 5 != 0 }
        ticks(context, 12, 73.5, 69.5, 1.6, ink)
        numerals(context, 14.5, 57, isUpright: false) { _ in ink }
        var fine = context
        fine.opacity = 0.34
        let leaf = Path(ellipseIn: CGRect(x: -9, y: -38, width: 18, height: 38))
        for i in 0..<24 {
            let turned = leaf.applying(CGAffineTransform(rotationAngle: Double(i) / 24 * 2 * .pi))
            fine.stroke(turned, with: .color(theme.color(.accent)), lineWidth: 0.4)
        }
        context.stroke(Self.circle(40), with: .color(theme.color(.accent)), lineWidth: 0.4)
    }

    private func drawDeco(_ context: GraphicsContext, _ theme: Theme) {
        let ink = theme.color(.ink), accent = theme.color(.accent)
        for r in [74.0, 72] { context.stroke(Self.circle(r), with: .color(accent), lineWidth: 0.6) }
        for i in 0..<60 {
            let k = abs((Double(i) + 7.5).truncatingRemainder(dividingBy: 15) - 7.5)
            let ray = Self.spoke(Double(i) / 60, 14 + k * 1.2, 37 - k * 1.6)
            context.stroke(ray, with: .color(accent.opacity(0.55)), lineWidth: 0.5)
        }
        for i in 0..<12 where i % 3 != 0 {
            for (off, r) in [(-0.0083, 63.0), (0, 56), (0.0083, 63)] {
                context.stroke(Self.spoke(Double(i) / 12 + off, 71, r), with: .color(ink), lineWidth: off == 0 ? 1.9 : 1)
            }
        }
        numerals(context, 21, 54.5) { _ in ink }
    }

    private func drawDiver(_ context: GraphicsContext, _ theme: Theme) {
        plate(context, theme)
        var glowing = context
        if theme.isDark { glowing.addFilter(.shadow(color: theme.color(.energy), radius: 4)) }
        let light = lume(theme)
        var marks = corner((-9, -70), (9, -70), (0, -53))
        for hour in [3.0, 6, 9] {
            marks.addPath(Path(roundedRect: CGRect(x: -3.3, y: -70, width: 6.6, height: 17), cornerRadius: 1.6),
                          transform: CGAffineTransform(rotationAngle: hour / 12 * 2 * .pi))
        }
        for i in 1..<12 where i % 3 != 0 { marks.addPath(Self.circle(4.6, Self.at(Double(i) / 12, 64))) }
        glowing.fill(marks, with: .color(light))
        ticks(context, 60, 75, 72.6, 0.7, theme.color(.ink3))
    }

    private func drawPop(_ context: GraphicsContext, _ theme: Theme) {
        let colors: [Int: Theme.Role] = [12: .heart, 3: .energy, 6: .accent, 9: .stress]
        numerals(context, 27, 53.5) { theme.color(colors[$0] ?? .ink) }
        let dots: [Theme.Role] = [.accent, .stress, .heart, .energy]
        for (n, i) in [1, 2, 4, 5, 7, 8, 10, 11].enumerated() {
            context.fill(Self.circle(3.3, Self.at(Double(i) / 12, 60)), with: .color(theme.color(dots[n % 4])))
        }
    }

    private func drawDisco(_ context: GraphicsContext, _ theme: Theme) {
        let accent = theme.color(.accent)
        for r in [74, 71.6, 69.2] { context.stroke(Self.circle(r), with: .color(accent), lineWidth: 0.55) }
        for i in 0..<12 where i % 3 != 0 {
            for off in [-0.0067, 0, 0.0067] {
                context.stroke(Self.spoke(Double(i) / 12 + off, 64, 52), with: .color(theme.color(.ink2)), lineWidth: 0.8)
            }
        }
        var glowing = context
        if theme.isDark { glowing.addFilter(.shadow(color: accent, radius: 5)) }
        numerals(glowing, 23, 51) { _ in theme.isDark ? accent.mix(with: .white, by: 0.3) : accent }
    }

    /// What shines in the dark.
    private func lume(_ theme: Theme) -> Color {
        theme.isDark ? Color.white.mix(with: theme.color(.energy), by: 0.42)
            : theme.color(.accent).mix(with: theme.color(.energy), by: 0.12)
    }

    private func plate(_ context: GraphicsContext, _ theme: Theme) {
        let panel = theme.color(.panel)
        let bright = theme.isDark ? panel.mix(with: theme.color(.ink), by: 0.045) : panel.mix(with: .white, by: 0.5)
        context.fill(Self.circle(76), with: .radialGradient(Gradient(colors: [bright, panel]), center: CGPoint(x: -26, y: -34),
                                                           startRadius: 6, endRadius: 95))
    }

    private func ticks(_ context: GraphicsContext, _ count: Int, _ from: Double, _ to: Double, _ width: Double, _ color: Color,
                       where isWanted: (Int) -> Bool = { _ in true }) {
        var path = Path()
        for i in 0..<count where isWanted(i) { path.addPath(Self.spoke(Double(i) / Double(count), from, to)) }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: self == .field ? .butt : .round))
    }

    private func numerals(_ context: GraphicsContext, _ size: Double, _ radius: Double, isUpright: Bool = true,
                          color: (Int) -> Color) {
        for (hour, path) in Numerals.of(self) {
            let place = Self.at(Double(hour) / 12, radius)
            var move = CGAffineTransform(translationX: place.x, y: place.y)
            if !isUpright { move = move.rotated(by: Double(hour) / 12 * 2 * .pi) }
            context.fill(path.applying(move.scaledBy(x: size / 100, y: size / 100)), with: .color(color(hour)))
        }
    }

    // MARK: Hands, drawn pointing up

    struct Part: Identifiable {
        var id: Int
        var path: Path
        var color: Color
        /// Drawn as a line so wide instead of filled.
        var width: Double?
    }

    struct Hands { var hour: [Part], minute: [Part], second: [Part], hub: [Part] }

    /// Nil: it tells the time in figures.
    func hands(_ theme: Theme) -> Hands? {
        let ink = theme.color(.ink), spark = theme.color(.spark)
        func parts(_ list: (Path, Color)...) -> [Part] { list.enumerated().map { Part(id: $0, path: $1.0, color: $1.1) } }
        func hub(_ r: Double, _ color: Color, _ inner: Double, _ dot: Color) -> [Part] {
            parts((Self.circle(r), color), (Self.circle(inner), dot))
        }
        switch self {
        case .wheel: return nil
        case .atelier:
            return Hands(hour: parts((rod(2.3, 41, 8), ink)), minute: parts((rod(1.6, 64, 10), ink)),
                         second: parts((rod(0.8, 66, 17), spark)), hub: hub(3.1, ink, 1.2, spark))
        case .studio:
            return Hands(hour: parts((rod(5.8, 36, 0), ink)), minute: parts((rod(4.1, 57, 0), ink)),
                         second: parts((rod(1.3, 62, 18), spark)), hub: hub(4.7, spark, 1.3, theme.color(.panel)))
        case .field:
            return Hands(hour: parts((sword(40, 4.6), ink)), minute: parts((sword(65, 3.7), ink)),
                         second: parts((rod(0.9, 58, 15), spark), (corner((0, -67), (2.6, -58), (-2.6, -58)), spark)),
                         hub: hub(3.6, ink, 1.4, spark))
        case .roma:
            return Hands(hour: apple(42, 28, 4.9, 1.25, ink), minute: apple(66.5, 49, 3.9, 0.95, ink),
                         second: parts((rod(0.6, 66, 17), spark), (Self.circle(2.6, CGPoint(x: 0, y: 13)), spark)),
                         hub: hub(3.2, ink, 1.1, theme.color(.ground)))
        case .deco:
            let diamond = { (r: Double) in polygon([(0, -r), (r, 0), (0, r), (-r, 0)]) }
            return Hands(hour: parts((kite(41, 5.2, 0.5), ink)), minute: parts((kite(66, 4.2, 0.4), ink)),
                         second: parts((rod(0.7, 66, 14), spark)), hub: parts((diamond(5), ink), (diamond(2), spark)))
        case .diver:
            let light = theme.isDark ? lume(theme) : theme.color(.panel).mix(with: theme.color(.energy), by: 0.25)
            let eye = CGPoint(x: 0, y: -26), drop = CGPoint(x: 0, y: -50)
            return Hands(
                hour: parts((Path(CGRect(x: -3, y: -36, width: 6, height: 36)), ink), (Self.circle(9, eye), ink),
                            (corner((0, -43), (4.4, -34), (-4.4, -34)), ink), (Self.circle(5.9, eye), light)),
                minute: parts((blade(67, 4, 2.7, 0), ink), (blade(62.5, 2.1, 1.4, -22), light)),
                second: parts((rod(0.9, 66, 14), spark), (Self.circle(3.5, drop), spark), (Self.circle(1.9, drop), light)),
                hub: hub(5, ink, 1.7, spark))
        case .pop:
            return Hands(hour: parts((rod(11, 35, 5), ink)), minute: parts((rod(7.6, 58, 4), ink)),
                         second: parts((Self.circle(3.4, CGPoint(x: 0, y: -70)), spark)),
                         hub: hub(7.6, spark, 2.8, theme.color(.ground)))
        case .disco:
            func trio(_ long: Double, _ apart: Double) -> [Part] {
                [-apart, 0, apart].enumerated().map { i, x in
                    let line = Path { $0.addLines([CGPoint(x: x, y: 6), CGPoint(x: x, y: -long + abs(x) * 1.3)]) }
                    return Part(id: i, path: line, color: ink, width: 1.15)
                }
            }
            return Hands(hour: trio(38, 3.1), minute: trio(63, 2.3), second: parts((rod(0.9, 65, 13), spark)),
                         hub: [Part(id: 0, path: Self.circle(5.6), color: theme.color(.ground)),
                               Part(id: 1, path: Self.circle(5), color: ink, width: 1.1),
                               Part(id: 2, path: Self.circle(2), color: spark)])
        }
    }

    private func rod(_ width: Double, _ up: Double, _ down: Double) -> Path {
        Path(roundedRect: CGRect(x: -width / 2, y: -up, width: width, height: up + down), cornerRadius: width / 2)
    }

    /// With a slit in it, which even-odd filling leaves open.
    private func sword(_ long: Double, _ w: Double) -> Path {
        polygon([(0, -long), (w, -long * 0.8), (w * 0.62, 7), (-w * 0.62, 7), (-w, -long * 0.8)],
                [(0, -long * 0.86), (-w * 0.42, -long * 0.77), (-w * 0.3, -long * 0.3), (w * 0.3, -long * 0.3),
                 (w * 0.42, -long * 0.77)])
    }

    private func kite(_ long: Double, _ w: Double, _ waist: Double) -> Path {
        polygon([(0, -long), (w, -long * waist), (0, 9), (-w, -long * waist)],
                [(0, -long * 0.8), (-w * 0.46, -long * waist), (0, -long * 0.2), (w * 0.46, -long * waist)])
    }

    private func blade(_ long: Double, _ wide: Double, _ narrow: Double, _ foot: Double) -> Path {
        polygon([(0, -long), (wide, -long + 9 * wide / 4), (narrow, foot), (-narrow, foot), (-wide, -long + 9 * wide / 4)])
    }

    /// A thin hand with a ring near its tip, as Breguet drew them.
    private func apple(_ long: Double, _ eye: Double, _ r: Double, _ w: Double, _ color: Color) -> [Part] {
        let tip = Path { path in
            path.move(to: CGPoint(x: -w * 1.5, y: -eye - r + 0.7))
            path.addQuadCurve(to: CGPoint(x: 0, y: -long), control: CGPoint(x: -w * 0.9, y: -long + 4))
            path.addQuadCurve(to: CGPoint(x: w * 1.5, y: -eye - r + 0.7), control: CGPoint(x: w * 0.9, y: -long + 4))
            path.closeSubpath()
        }
        return [Part(id: 0, path: Path(CGRect(x: -w, y: -eye + r * 0.8, width: w * 2, height: eye - r * 0.8 + 9)), color: color),
                Part(id: 1, path: Self.circle(r * 0.79, CGPoint(x: 0, y: -eye)), color: color, width: r * 0.42),
                Part(id: 2, path: tip, color: color)]
    }

    private func corner(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double)) -> Path { polygon([a, b, c]) }

    private func polygon(_ shapes: [(Double, Double)]...) -> Path {
        Path { path in
            for shape in shapes {
                path.addLines(shape.map { CGPoint(x: $0.0, y: $0.1) })
                path.closeSubpath()
            }
        }
    }

    // MARK: Places

    /// `turns`: the share of a full turn, clockwise from the top.
    static func at(_ turns: Double, _ r: Double) -> CGPoint { CGPoint(x: sin(turns * 2 * .pi) * r, y: -cos(turns * 2 * .pi) * r) }
    static func spoke(_ turns: Double, _ from: Double, _ to: Double) -> Path {
        Path { $0.addLines([at(turns, from), at(turns, to)]) }
    }
    static func circle(_ r: Double, _ middle: CGPoint = .zero) -> Path {
        Path(ellipseIn: CGRect(x: middle.x - r, y: middle.y - r, width: r * 2, height: r * 2))
    }
}

/// The numerals as outlines around 0, 0, 100 for one em (tools/make_numerals.py).
enum Numerals {
    static func of(_ face: ClockFace) -> [Int: Path] { all[face.rawValue] ?? [:] }

    private static let all: [String: [Int: Path]] = {
        guard let url = Bundle.main.url(forResource: "numerals", withExtension: "json"), let data = try? Data(contentsOf: url),
              let faces = try? JSONDecoder().decode([String: [String: String]].self, from: data) else { return [:] }
        let roman = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"]
        return faces.mapValues { numerals in
            Dictionary(uniqueKeysWithValues: numerals.compactMap { text, outline in
                (Int(text) ?? roman.firstIndex(of: text).map { $0 + 1 }).map { ($0, Path(outline: outline)) }
            })
        }
    }()
}

extension Path {
    /// From the letters M, L, H, V, Q, C and Z with places counted from 0, 0.
    fileprivate init(outline: String) {
        self.init()
        var letter: Character = "Z", numbers: [Double] = [], word = "", at = CGPoint.zero
        func points() -> [CGPoint] {
            stride(from: 0, to: numbers.count - 1, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
        }
        func end(of path: inout Path) {
            if let number = Double(word) { numbers.append(number) }
            word = ""
            switch letter {
            // Places after the first of a move are lines.
            case "M":
                for (i, point) in points().enumerated() { if i == 0 { path.move(to: point) } else { path.addLine(to: point) } }
            case "L": points().forEach { path.addLine(to: $0) }
            case "H": numbers.forEach { path.addLine(to: CGPoint(x: $0, y: at.y)) }
            case "V": numbers.forEach { path.addLine(to: CGPoint(x: at.x, y: $0)) }
            case "Q":
                for i in stride(from: 0, to: points().count - 1, by: 2) {
                    path.addQuadCurve(to: points()[i + 1], control: points()[i])
                }
            case "C":
                for i in stride(from: 0, to: points().count - 2, by: 3) {
                    path.addCurve(to: points()[i + 2], control1: points()[i], control2: points()[i + 1])
                }
            default: if !path.isEmpty { path.closeSubpath() }
            }
            at = path.currentPoint ?? at
            numbers = []
        }
        for character in outline {
            if character.isLetter {
                end(of: &self)
                letter = character
            } else if character == " " || character == "," {
                if let number = Double(word) { numbers.append(number) }
                word = ""
            } else {
                word.append(character)
            }
        }
        end(of: &self)
    }
}
