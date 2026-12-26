import ScreenData
import SwiftUI

/// One activity on the whole screen: its way on the map, and a panel that follows the finger.
struct TripView: View {
    var title: String
    var page: ActivityPage
    var words: Words
    /// The saved route it was on.
    var trail: (name: String, line: [Place])?
    var finger: WayFinger
    var close: () -> Void
    @State private var drawing: TripDrawing?
    @State private var measure: Strip.Kind?
    @State private var isSatellite = Show.asked.page == "tripsatellite"
    @State private var isMoved = false
    @State private var wholeAsked = 0
    @State private var panelHeight = 0.0

    /// What the way can be coloured by, as far as it was recorded.
    private var measures: [Strip.Kind] {
        [.height, .heart, .speed].filter { kind in page.strips.contains { $0.kind == kind } }
    }

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .bottom) {
                if let drawing, panelHeight > 0 {
                    TripMapLayer(drawing: drawing, page: page, words: words, finger: finger, measure: measure,
                                 covered: (space.safeAreaInsets.top + 54, panelHeight + 8), isSatellite: isSatellite,
                                 wholeAsked: wholeAsked, moved: { isMoved = true })
                        .ignoresSafeArea()
                }
                TripPanel(title: title, trailName: trail?.name, page: page, words: words, finger: finger,
                          measures: measures, measure: $measure)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { panelHeight = $0 }
                    .padding(.horizontal, 8).padding(.bottom, 8)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .background { Ground() }
        .overlay(alignment: .top) { controls }
        .tint(.accent)
        .onAppear {
            let kinds = measures
            drawing = TripDrawing(page, words: words, trail: trail?.line ?? [], measures: kinds)
            measure = Show.asked.page == "tripheart" && kinds.contains(.heart) ? .heart : kinds.first
        }
        .accessibilityAction(.escape, close)
        .settles("trip", "tripheld", "tripheart", "tripsatellite", "tripbreak", after: .seconds(2))
    }

    private var controls: some View {
        HStack(alignment: .top) {
            Button("Close", systemImage: "xmark", action: close).modifier(RoundGlass())
            Spacer()
            VStack(spacing: 0) {
                if isMoved {
                    Button("Whole way", systemImage: "arrow.down.right.and.arrow.up.left") {
                        wholeAsked += 1
                        isMoved = false
                    }
                    .modifier(RoundGlass(isAlone: false))
                }
                Button(isSatellite ? "Map" : "Satellite", systemImage: isSatellite ? "map.fill" : "globe.americas.fill") {
                    isSatellite.toggle()
                }
                .modifier(RoundGlass(isAlone: false))
            }
            .glassEffect(.regular.interactive(), in: .capsule)
            .animation(.settle, value: isMoved)
        }
        .padding(.horizontal, 16).padding(.top, 4)
    }
}

/// Only this is made again while the finger moves along the way.
private struct TripMapLayer: View {
    var drawing: TripDrawing
    var page: ActivityPage
    var words: Words
    var finger: WayFinger
    var measure: Strip.Kind?
    var covered: (top: CGFloat, bottom: CGFloat)
    var isSatellite: Bool
    var wholeAsked: Int
    var moved: () -> Void

    var body: some View {
        TripMap(drawing: drawing, measure: measure,
                dot: finger.isHeld ? page.moment(at: finger.share)?.place : nil,
                covered: covered, isSatellite: isSatellite, wholeAsked: wholeAsked,
                touched: { finger.tap($0) }, moved: moved)
    }
}

/// The name, three figures and one graph, as a whole or at the place under the finger.
private struct TripPanel: View {
    var title: String
    var trailName: String?
    var page: ActivityPage
    var words: Words
    var finger: WayFinger
    var measures: [Strip.Kind]
    @Binding var measure: Strip.Kind?

    var body: some View {
        let share = finger.isHeld ? finger.share : nil
        let moment = share.flatMap(page.moment)
        VStack(spacing: 12) {
            name
            HStack(alignment: .top, spacing: 8) {
                ForEach(figures(moment), id: \.name) { NamedFigure(value: $0.value, name: $0.name) }
            }
            if measures.count > 1 {
                Picker("Graph", selection: $measure) {
                    ForEach(measures, id: \.self) { Text($0.name(page.row.doing)).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
            }
            if let strip = page.strips.first(where: { $0.kind == measure }) {
                graph(strip, share: share, moment: moment)
            }
        }
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 22)
        .background { PanelGround() }
        .clipShape(.rect(cornerRadius: 36, style: .continuous))
        .titleSize()
    }

    private var name: some View {
        HStack(spacing: 8) {
            Text(title).font(.head(19, like: .headline)).foregroundStyle(Color.ink).lineLimit(1)
            Spacer(minLength: 0)
            if let trailName {
                HStack(spacing: 5) {
                    Image(systemName: "signpost.right")
                    // Said once, where the activity is named like the trail.
                    if trailName != title { Text(trailName).lineLimit(1) }
                }
                .font(.subheadline).foregroundStyle(Color.ink2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Trail: \(trailName)")
            }
        }
    }

    private func figures(_ moment: ActivityPage.Moment?) -> [(value: String, name: String)] {
        var list: [(value: String, name: String)] = []
        if let moment {
            if let distance = moment.distance { list.append((words.distance(distance), "Distance")) }
            if let elevation = moment.elevation { list.append((words.height(elevation), "Elevation")) }
            list.append((words.length(moment.minute - page.row.start), "Time"))
        } else {
            if let distance = page.row.distance { list.append((words.distance(distance), "Distance")) }
            if let climb = page.row.climb { list.append((words.height(Double(climb)), "Climb")) }
            if let moving = page.facts.moving, let whole = page.facts.whole, whole - moving > 60 {
                list.append((words.length(moving / 60), "Moving"))
            } else {
                list.append((words.length(page.row.length), "Time"))
            }
        }
        return list
    }

    private func graph(_ strip: Strip, share: Double?, moment: ActivityPage.Moment?) -> some View {
        let doing = page.row.doing
        func written(_ value: Double) -> String { strip.kind.written(value, doing, words) }
        // Heart rate and pace of the moment, small, but for the one the graph shows.
        var beside: [String] = []
        if let share, let moment {
            if strip.kind != .heart, let heart = moment.heart { beside.append("\(heart) bpm") }
            if strip.kind != .speed, let speed = page.strips.first(where: { $0.kind == .speed }),
               let value = speed.value(at: share) {
                beside.append(speed.kind.written(value, doing, words))
            }
        }
        return VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(share.map { strip.value(at: $0).map(written) ?? " " } ?? " ").fontWeight(.semibold)
                    .foregroundStyle(Color.ink)
                Spacer(minLength: 8)
                Text(beside.isEmpty ? " " : beside.joined(separator: "  ·  ")).foregroundStyle(Color.ink2)
            }
            .font(.footnote).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            StripPlot(strip: strip, breaks: page.breaks, doing: doing, words: words, share: share,
                      move: { finger.hold($0, metres: page.metres, words: words) }, tap: { finger.tap($0) },
                      isShaded: true)
                .frame(height: 72)
        }
        .stripAccessibility(strip, doing: doing, words: words, share: share, tap: { finger.tap($0) })
    }
}
