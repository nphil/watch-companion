import Outland
import SwiftUI
import Trails

extension PresentationDetent {
    /// The panel under the map: its field alone, or the list below a good part of the map.
    static let trailsLow = PresentationDetent.height(84)
    static let trailsMiddle = PresentationDetent.fraction(TrailsView.middle)
    /// While somebody draws: what it takes so far and how it can end, below as much map as there can be.
    static let trailsDraw = PresentationDetent.height(186)
}

/// Finding a trail: Apple's map with all trails on it, and over it a panel with a field for a place, the list, and the
/// trail someone looks at.
struct TrailsView: View {
    nonisolated static let middle = 0.5

    var book: Book
    @State private var stop = PresentationDetent.trailsMiddle
    @State private var isPanelShown = true
    @State private var isSatellite = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { space in
            let whole: CGFloat = space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom
            TrailsMapLayer(model: book.trails, covered: (space.safeAreaInsets.top + 60, covered(whole)), isSatellite: isSatellite,
                           showsPerson: !book.isSample) { stop = .trailsMiddle }
                .ignoresSafeArea()
        }
        .overlay(alignment: .top) { controls }
        // The page goes once its panel is gone: both at once would make the map vanish.
        .sheet(isPresented: $isPanelShown, onDismiss: { dismiss() }) {
            TrailsPanel(book: book, stop: $stop)
                .presentationDetents([book.trails.isDrawing ? .trailsDraw : .trailsLow, .trailsMiddle, .large], selection: $stop)
                .presentationBackgroundInteraction(.enabled(upThrough: .trailsMiddle))
                .presentationDragIndicator(.visible)
                // Glass alone takes the map's colours, whatever they are, and the words on it lose theirs.
                .presentationBackground { Color.ground.opacity(0.86).background(.ultraThinMaterial) }
                // Turned on its side, too: over the whole screen it would hide the cross.
                .presentationCompactAdaptation(horizontal: .sheet, vertical: .sheet)
                .interactiveDismissDisabled()
                .tint(.accent)
        }
        .tint(.accent)
        .task { book.trails.open() }
        // The stops change with it, so the one it stands at must be one of them.
        .onChange(of: book.trails.isDrawing, initial: true) { _, isDrawing in
            if isDrawing { stop = .trailsDraw } else if stop == .trailsDraw { stop = .trailsMiddle }
        }
        .sensoryFeedback(.selection, trigger: book.trails.visit?.trail.id) { _, new in new != nil }
    }

    /// How much of the map lies under the panel. Pulled up all the way it stays as it was: nobody sees it then.
    private func covered(_ whole: CGFloat) -> CGFloat {
        switch stop {
        case .trailsLow: 100
        case .trailsDraw: 210
        default: whole * Self.middle
        }
    }

    private var controls: some View {
        HStack(alignment: .top, spacing: 8) {
            Button("Close", systemImage: "xmark", action: close).modifier(RoundGlass())
            SearchPill(model: book.trails).frame(maxWidth: .infinity)
            VStack(spacing: 0) {
                Button("Near me", systemImage: "location", action: findNearby).modifier(RoundGlass(isAlone: false))
                if !book.trails.isDrawing {
                    Button("Draw route", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath", action: draw)
                        .modifier(RoundGlass(isAlone: false))
                }
                Button(isSatellite ? "Map" : "Satellite", systemImage: isSatellite ? "map.fill" : "globe.americas.fill") {
                    isSatellite.toggle()
                }
                .modifier(RoundGlass(isAlone: false))
            }
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.horizontal, 16).padding(.top, 4)
    }

    private func findNearby() {
        if !book.trails.isDrawing { stop = .trailsMiddle }
        book.trails.searchNearby()
    }

    private func draw() {
        book.trails.drawing.open(beside: book.routes)
        book.trails.isDrawing = true
    }

    private func close() {
        book.trails.stop()
        (book.trails.visit, book.trails.isDrawing) = (nil, false)
        isPanelShown = false
    }
}

/// A round button that floats, or a part of one that holds several.
struct RoundGlass: ViewModifier {
    var isAlone = true

    func body(content: Content) -> some View {
        let button = content.labelStyle(.iconOnly).font(.system(size: 18, weight: .medium)).foregroundStyle(Color.ink)
            .buttonStyle(RoundStyle())
        if isAlone { button.glassEffect(.regular.interactive(), in: .circle) } else { button }
    }

    private struct RoundStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.frame(width: 46, height: 46).contentShape(.circle).opacity(configuration.isPressed ? 0.6 : 1)
        }
    }
}

/// Only this is made again while a finger walks along a trail.
private struct TrailsMapLayer: View {
    var model: TrailsModel
    var covered: (top: CGFloat, bottom: CGFloat)
    var isSatellite: Bool
    var showsPerson: Bool
    /// A trail on the map was touched.
    var opened: () -> Void

    var body: some View {
        let visit: TrailVisit? = model.visit, drawing: RouteDrawing? = model.isDrawing ? model.drawing : nil
        TrailMap(trails: (model.rows + model.rounds).map(\.trail), walked: model.walkedTrails, chosen: visit?.trail, line: visit?.shape?.line,
                 spot: drawing?.spot ?? visit?.spot, drawn: drawing?.drawn, goal: model.goal, covered: covered, isSatellite: isSatellite, showsPerson: showsPerson && model.person != nil,
                 moved: { model.seen = $0 },
                 touched: { trail in
                     model.look(at: trail)
                     opened()
                 },
                 placed: { model.drawing.touch($0, reach: $1) }, takenBack: model.drawing.undo)
    }
}

extension RouteDrawing {
    fileprivate var drawn: TrailMap.Drawn {
        TrailMap.Drawn(line: line, straight: straight, places: places, ahead: ahead, view: view)
    }

    /// Where the finger on its heights is on the ground.
    fileprivate var spot: MapPlace? { held.flatMap { shape?.place(at: $0) } }
}

/// What can be done with the land in sight, and how far a search is.
private struct SearchPill: View {
    var model: TrailsModel

    private enum Face: Equatable { case none, ask, tooWide, busy }

    private var face: Face {
        if model.isSearching { return .busy }
        return switch model.offer {
        case .nothing: .none
        case .search: .ask
        case .tooWide: .tooWide
        }
    }

    var body: some View {
        ZStack {
            switch face {
            case .none: Color.clear
            case .ask:
                Button { model.searchHere() } label: { capsule { Text("Search here").foregroundStyle(Color.ink) } }
                    .buttonStyle(PressStyle()).transition(.opacity.combined(with: .scale(0.94)))
            case .tooWide:
                capsule { Text("Zoom in").foregroundStyle(Color.ink2) }.transition(.opacity.combined(with: .scale(0.94)))
            case .busy: busy.transition(.opacity.combined(with: .scale(0.94)))
            }
        }
        .frame(height: 46)
        .animation(.settle, value: face)
        .fixedPlaceSize()
    }

    private func capsule(@ViewBuilder _ label: () -> some View) -> some View {
        label().font(.system(.subheadline, weight: .semibold)).lineLimit(1)
            .frame(width: 164, height: 46).contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var busy: some View {
        capsule {
            HStack(spacing: 0) {
                Text(share == nil ? "Locating" : "Searching").foregroundStyle(Color.ink).frame(maxWidth: .infinity)
                Button("Stop", systemImage: "xmark", action: model.stop).labelStyle(.iconOnly)
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(Color.ink2)
                    .frame(width: 44, height: 46).contentShape(.rect).buttonStyle(PressStyle())
            }
            .background(alignment: .leading) {
                Rectangle().fill(Color.energyFill.opacity(0.8)).scaleEffect(x: share ?? 0, anchor: .leading)
                    .animation(.linear(duration: 0.25), value: share)
            }
            .clipShape(.capsule)
        }
    }

    private var share: Double? {
        if case .searching(let share) = model.phase { return share }
        return nil
    }
}
