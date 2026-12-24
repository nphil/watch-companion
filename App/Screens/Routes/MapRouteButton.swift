import AppCore
import AppSources
import Outland
import SwiftUI

/// The one button of a route where the watch has Outland: it puts the route onto Outland's map.
struct MapRouteButton: View {
    var book: Book
    var app: ListedApp
    var id: String

    var body: some View {
        GetButton(phase: phase, waiting: waiting, get: get, stop: { book.mapRoutes.remove(id) })
    }

    private var isAdding: Bool { book.mapRoutes.adding.contains(id) }

    private var phase: GetPhase {
        if isAdding { return .waiting }
        switch book.mapRoutes.route(id)?.state {
        case nil: return .ask("Send to watch")
        case .sending(let share): return .moving(share)
        case .onWatch: return .done("On watch")
        case .waiting, .onPhone: return book.mapRoutes.isAppTooOld ? update : .waiting
        }
    }

    /// Outland on the watch is too old for routes: first it is brought up to date.
    private var update: GetPhase {
        switch app.button {
        case .update: .ask("Update \(app.name)")
        case .moving(let share): .moving(share)
        case .failed(let failure): .failed(failure.words)
        default: .waiting
        }
    }

    /// Outland takes it only while it is open.
    private var waiting: String {
        if isAdding { return "Preparing" }
        return book.watch.isConnected ? "Open \(app.name) on watch" : "Waiting for watch"
    }

    private func get() {
        let isWaiting: Bool = book.mapRoutes.route(id) != nil
        if isWaiting { book.mapRoutes.open() } else { book.mapRoutes.add(id, isWatchThere: book.watch.isConnected) }
    }
}

/// The maps of the land a route runs through: on the watch, on their way, or still to be made.
struct RouteMapsRow: View {
    var book: Book
    var id: String
    var land: RouteLand

    var body: some View {
        Row(symbol: Image(systemName: "map"), title: land.maps.count + land.missing.count == 1 ? "Map" : "Maps") {
            GetButton(phase: phase, isSmall: true, get: { book.mapRoutes.getMaps(id) }, stop: stop)
        }
    }

    private var isMaking: Bool {
        guard case .making = book.mapRoutes.jobs[id] else { return false }
        return !land.missing.isEmpty
    }

    private var stop: (() -> Void)? { isMaking ? { book.mapRoutes.stopMaps(id) } : nil }

    private var phase: GetPhase {
        switch book.mapRoutes.jobs[id] {
        case .making(let share) where isMaking: return .moving(share)
        case .failed(let failure): return .failed(failure.words)
        default: break
        }
        let states: [ShelfMap.State] = land.maps.map(\.state)
        if !land.missing.isEmpty { return .ask("Get") }
        // Before all others and still without room: then the iPhone hands over what the watch needs on the way.
        if states.contains(.onPhone) { return isFirst ? .done("On iPhone") : .ask("Get") }
        if states.allSatisfy({ $0 == .onWatch }) { return .done("On watch") }
        let shares: [Double] = states.map(Self.share)
        return states.allSatisfy { $0 == .waiting } ? .waiting : .moving(shares.reduce(0, +) / Double(shares.count))
    }

    private var isFirst: Bool {
        Set(book.apps.maps.prefix(land.maps.count).map(\.id)) == Set(land.maps.map(\.id)) && land.maps.allSatisfy(\.isForWatch)
    }

    private static func share(_ state: ShelfMap.State) -> Double {
        switch state {
        case .onWatch: 1
        case .sending(let share): share
        case .waiting, .onPhone: 0
        }
    }
}
