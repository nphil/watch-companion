import AppCore
import AppSources
import Diagnostics
import Foundation
import Observation
import Outland
import UIKit
import WatchLink

/// The radio's side of the page Apps: the link, or a made-up watch.
protocol AppsLink: AppHands {
    func askApps() async
    /// False when no watch is there.
    func removeApp(_ app: WatchApp) async -> Bool
    func openApp(id: String) async
}

/// Apps and maps as the screens show them: what the watch lists, what the sources offer and what is on its way. The
/// work itself is `AppShop`'s and `MapShelf`'s, for the real watch and the made-up one alike.
@MainActor
@Observable
final class AppsModel {
    /// A map on its way to this iPhone.
    enum MapJob: Equatable {
        case moving(Double)
        case failed(String)
    }

    private(set) var list = AppList()
    private(set) var sources: [AppSource] = []
    /// Nil until the watch was met.
    private(set) var watchApps: WatchApps?
    private(set) var maps: [ShelfMap] = []
    private(set) var mapJobs: [String: MapJob] = [:]
    private(set) var catalogs: [URL: MapCatalog] = [:]
    private(set) var failedCatalogs: Set<URL> = []
    /// The apps of the update cards. One stays a moment after it is installed.
    private(set) var cards: [String] = []
    /// Goes up with every app that arrived on the watch.
    private(set) var installs = 0
    /// The map of the ground around this iPhone, while it is made and when it could not be.
    enum AroundJob: Equatable {
        case locating
        case making(Double)
        case failed(AroundFailure)
    }

    private(set) var aroundJob: AroundJob?
    /// The job was started here, so it can be stopped here: the watch can ask for a map as well.
    var isAroundOurs: Bool { aroundTask != nil }
    /// A short answer for the pages to show.
    var answer: String?
    /// Nil for a brand without a store, and for made-up data, which asks no network.
    @ObservationIgnored let pictures: StorePictures?

    @ObservationIgnored private let shop: AppShop?
    @ObservationIgnored let shelf: MapShelf?
    @ObservationIgnored private let web: any Web
    @ObservationIgnored private let link: any AppsLink
    /// Where the watch's list is kept, so that it is there while the watch is away. Nil keeps none.
    @ObservationIgnored private let cache: URL?
    @ObservationIgnored private let write: (String, LogLevel) -> Void
    @ObservationIgnored private let inbox: AsyncStream<Message>.Continuation
    @ObservationIgnored private var progress: [String: AppProgress] = [:]
    @ObservationIgnored private var product: Int?
    @ObservationIgnored private var serial: String?
    @ObservationIgnored private var leaving: Set<String> = []
    @ObservationIgnored private var mapTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored let around: MapAround?
    @ObservationIgnored private var aroundTask: Task<Void, Never>?
    /// Goes up with every start and stop, so that an outdated run says nothing.
    @ObservationIgnored private var aroundRun = 0
    @ObservationIgnored private var refreshed = Date.distantPast
    /// When the watch last listed its apps. After a short gap that is still true: what changes the list asks for it again.
    @ObservationIgnored private var listed = Date.distantPast
    private static let listLasts: TimeInterval = 600
    /// The person asked for this app just now: open it once it has arrived.
    @ObservationIgnored private var wish: (id: String, until: Date)?

    /// What the shop hears, one after the other in the order it happened.
    private enum Message: Sendable {
        case event(AppsEvent)
        case ready
    }

    private static let cardStays = Duration.milliseconds(1300)
    static let wishLasts: TimeInterval = 120

    init(shop: AppShop?, shelf: MapShelf?, web: any Web, link: any AppsLink, cache: URL?, pictures: StorePictures? = nil,
         around: MapAround? = nil, note: @escaping (String, LogLevel) -> Void) {
        (self.pictures, self.around) = (pictures, around)
        (self.shop, self.shelf, self.web, self.link, self.cache, write) = (shop, shelf, web, link, cache, note)
        let (messages, inbox) = AsyncStream.makeStream(of: Message.self)
        self.inbox = inbox
        maps = shelf?.maps ?? []
        if let shop {
            Task { [weak self] in
                for await message in messages {
                    switch message {
                    case .event(let event): await shop.heard(event)
                    case .ready: await shop.watchIsReady()
                    }
                    await self?.read()
                }
            }
            Task { [weak self] in
                let changes = await shop.changes()
                await self?.read()
                for await _ in changes { await self?.read() }
            }
        }
        if let shelf {
            let events = shelf.events()
            Task { [weak self] in
                for await event in events {
                    switch event {
                    case .changed:
                        self?.maps = shelf.maps
                        self?.heard(making: shelf.making)
                    case .note(let text): self?.note("Outland: \(text)")
                    }
                }
            }
        }
    }

    var hasMapsRoom: Bool { shelf != nil }

    /// The apps on their way to the watch, and those that are there.
    var underWay: [ListedApp] {
        let installed = list.installed, others = progress.keys.filter { id in !installed.contains { $0.id == id } }
        return others.sorted().compactMap { id in
            var app = list.app(id)
            // The watch's own list comes a moment later.
            if progress[id] == .installed { app?.button = .installed }
            return app
        } + installed
    }

    // MARK: The watch

    /// Which watch the list is about.
    func meet(serial: String, product: Int?) {
        if let product { self.product = product }
        guard serial != self.serial else { return settle() }
        self.serial = serial
        listed = .distantPast
        watchApps = cache.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(KeptList.self, from: $0) }
            .flatMap { $0.serial == serial ? $0.apps : nil }
        settle()
    }

    func forgetWatch() {
        (serial, product, watchApps, wish) = (nil, nil, nil, nil)
        if let cache { try? FileManager.default.removeItem(at: cache) }
        settle()
    }

    /// A conversation has started: ask for the list, and send what waits.
    func watchIsReady() {
        inbox.yield(.ready)
        Task {
            if Date.now.timeIntervalSince(listed) > Self.listLasts { await link.askApps() }
            await refresh(olderThan: 6 * 3600)
        }
    }

    func heard(_ event: AppsEvent) {
        inbox.yield(.event(event))
        switch event {
        case .list(let apps):
            let twice = Dictionary(grouping: apps.apps, by: \.id).values.filter { $0.count > 1 }
                .map { ", \($0[0].name) as " + $0.map(\.kind.rawValue).joined(separator: " and ") }.sorted()
            note("Apps: \(apps.apps.count) on the watch, \(apps.freeBytes) bytes free" + twice.joined())
            listed = .now
            watchApps = apps
            keep(apps)
            settle()
            if let shop {
                let product = product
                Task { await shop.updateByItself(apps.apps, on: product) }
            }
        case .sending:
            break
        case .installed:
            note("Apps: installed")
            installs += 1
            Task { await link.askApps() }
        case .failed(_, let failure):
            note("Apps: not installed, \(failure.rawValue)", .problem)
            wish = nil
        case .removed(let id):
            note("Apps: deleted")
            if let name = list.app(id)?.name { answer = "\(name) deleted" }
            watchApps?.apps.removeAll { $0.id == id }
            settle()
            Task {
                await shop?.cancel(id)
                await link.askApps()
            }
        case .notRemoved:
            note("Apps: not deleted", .problem)
            answer = "Not deleted"
        case .opened:
            note("Apps: opened")
        case .notOpened(let id):
            note("Apps: not opened", .problem)
            // The watch does not let every phone open an app; its owner always can.
            if let name = list.app(id)?.name { answer = "Open \(name) on watch" }
        case .told, .options, .woken:
            break
        }
    }

    // MARK: What the screens do

    /// Reads the sources again, unless that happened within `age` seconds. False when one does not answer: the next
    /// call tries again, however soon.
    @discardableResult
    func refresh(olderThan age: TimeInterval = 0) async -> Bool {
        guard let shop, Date.now.timeIntervalSince(refreshed) > age else { return true }
        refreshed = .now
        // A task of its own: leaving the page must not cut it off.
        let isRead = await Task { await shop.refresh() }.value
        if !isRead { refreshed = .distantPast }
        // What came out since goes to the watch by itself, where the source is set to do so.
        if isRead, let apps = watchApps?.apps { await shop.updateByItself(apps, on: product) }
        await read()
        return isRead
    }

    /// The page Apps came up, or the watch came or went while it is up.
    func appear() async {
        await link.askApps()
        await refresh(olderThan: 300)
    }

    /// Pulling a page down. False when a source does not answer.
    func pull() async -> Bool {
        await link.askApps()
        return await refresh()
    }

    /// Get, Update and Try again.
    func get(_ app: ListedApp, isWatchThere: Bool) {
        guard let shop, let offer = app.offer else { return }
        if offer.feature == Self.outland, isWatchThere { wish = (app.id, .now + Self.wishLasts) }
        let product = product
        Task {
            await shop.get(offer, for: product)
            await read()
        }
    }

    func stop(_ id: String) {
        if wish?.id == id { wish = nil }
        Task {
            await shop?.cancel(id)
            await read()
        }
    }

    func delete(_ app: ListedApp) {
        guard let onWatch = app.onWatch else { return }
        Task {
            if await !link.removeApp(onWatch) { answer = "Watch not connected" }
        }
    }

    /// The new source, or why there is none.
    func add(_ text: String) async throws(SourceError) {
        guard let shop else { return }
        do {
            try await shop.add(text)
        } catch {
            throw error as? SourceError ?? .unreachable
        }
        note("Apps: source added")
        await read()
        answer = "Source added"
    }

    func remove(source: URL) {
        Task {
            await shop?.remove(source)
            await read()
            note("Apps: source removed")
            answer = "Source removed"
        }
    }

    func set(source: URL, isAutomatic: Bool) {
        Task {
            await shop?.set(source, isAutomatic: isAutomatic)
            await read()
            if isAutomatic, let apps = watchApps?.apps { await shop?.updateByItself(apps, on: product) }
        }
    }

    // MARK: Maps

    static let outland = "outland"
    /// The watch's half of the faces.
    static let faces = "faces"

    /// The app that works with a part of this one: the one on the watch, else the first a source offers.
    func app(for feature: String) -> ListedApp? {
        if let app = list.installed.first(where: { $0.offer?.feature == feature }) { return app }
        return sources.lazy.flatMap(\.apps).first { $0.feature == feature }.flatMap { list.app($0.id) }
    }

    func loadCatalog(_ address: URL) async {
        failedCatalogs.remove(address)
        do {
            catalogs[address] = try await MapCatalog(from: address, over: web)
        } catch {
            if catalogs[address] == nil { failedCatalogs.insert(address) }
        }
    }

    /// Downloads a map. Outland, here `app`, is opened on the watch to take it.
    func get(_ map: OfferedMap, for app: String, isWatchThere: Bool) {
        guard let shelf, mapTasks[map.id] == nil else { return }
        mapJobs[map.id] = .moving(0)
        let until = Date.now + Self.wishLasts
        mapTasks[map.id] = Task { [web] in
            do {
                try await shelf.get(map, over: web) { share in
                    Task { @MainActor in self.downloaded(map.id, share) }
                }
                mapTasks[map.id] = nil
                mapJobs[map.id] = nil
                maps = shelf.maps
                note("Outland: map added")
                if isWatchThere { fetch(app, until: until) }
            } catch {
                // Stopped by the person: the job is gone already.
                guard !Task.isCancelled else { return }
                mapTasks[map.id] = nil
                mapJobs[map.id] = .failed(Self.words(for: error))
            }
        }
    }

    func stopMap(_ id: String) {
        mapTasks.removeValue(forKey: id)?.cancel()
        mapJobs[id] = nil
    }

    var canMakeMaps: Bool { around != nil && shelf != nil }

    /// Makes a map of the ground around this iPhone. Outland, here `app`, is opened on the watch to take it. It goes on
    /// when the page is left, and in the background as long as iOS allows.
    func mapAroundMe(for app: String, isWatchThere: Bool) {
        guard let around, aroundTask == nil else { return }
        aroundRun += 1
        let run = aroundRun
        aroundJob = .locating
        aroundTask = Task {
            await withBackgroundTime("map") { await self.make(around, run: run, for: app, isWatchThere) }
        }
    }

    /// The cross, and leaving a failure behind.
    func stopAround() {
        aroundRun += 1
        aroundTask?.cancel()
        (aroundTask, aroundJob) = (nil, nil)
    }

    private func make(_ around: MapAround, run: Int, for app: String, _ isWatchThere: Bool) async {
        do {
            let place = try await around.place()
            guard run == aroundRun else { return }
            aroundJob = .making(0)
            let start = Date.now
            try await around.make(place.latitude, place.longitude) { share in
                Task { @MainActor in self.made(run, share) }
            }
            guard run == aroundRun else { return }
            (aroundTask, aroundJob) = (nil, nil)
            maps = shelf?.maps ?? []
            note("Outland: map made, \(Int(Date.now.timeIntervalSince(start).rounded())) s")
            if isWatchThere { fetch(app, until: .now + Self.wishLasts) }
        } catch {
            // Stopped by the person: the job is gone already.
            guard run == aroundRun else { return }
            let failure = Task.isCancelled ? .stopped : AroundFailure(error)
            (aroundTask, aroundJob) = (nil, .failed(failure))
            note("Outland: map not made, \(failure.reason)", .problem)
        }
    }

    /// How far the map is that the watch asked for.
    private func heard(making share: Double?) {
        guard aroundTask == nil else { return }
        if let share { aroundJob = .making(share) } else if case .making = aroundJob { aroundJob = nil }
    }

    private func made(_ run: Int, _ share: Double) {
        if run == aroundRun, case .making(let before) = aroundJob, share > before { aroundJob = .making(share) }
    }

    /// Something new is there for Outland: it opens on the watch and takes it.
    func fetch(_ app: String, until: Date) {
        switch list.app(app)?.button {
        case .moving, .waiting: wish = (app, until)  // on its way itself: once it has arrived
        default: open(app, until: until)
        }
    }

    func removeMap(_ id: String) {
        shelf?.remove(id)
        maps = shelf?.maps ?? []
    }

    func setForWatch(_ id: String, _ isForWatch: Bool) {
        shelf?.setForWatch(id, isForWatch)
        maps = shelf?.maps ?? []
    }

    // MARK: Inside

    func note(_ text: String, _ level: LogLevel = .normal) { write(text, level) }

    /// Takes over what the shop knows now.
    func read() async {
        guard let shop else { return }
        let sources = await shop.sources, progress = await shop.progress
        if sources != self.sources { self.sources = sources }
        self.progress = progress
        settle()
    }

    /// Puts the list and the update cards together again.
    private func settle() {
        let before = list
        let next = AppList(watch: watchApps, sources: sources, progress: progress, product: product)
        var cards = cards
        for app in next.updates where !cards.contains(app.id) { cards.append(app.id) }
        for id in cards {
            let app = next.app(id)
            switch app?.button {
            case .update, .moving, .waiting, .failed: continue
            case .installed where app?.hasUpdate == false:
                if leaving.insert(id).inserted { leave(id) }
            default:
                if !leaving.contains(id) { cards.removeAll { $0 == id } }
            }
        }
        if next != before { list = next }
        if cards != self.cards { self.cards = cards }
        // Not before: while an update is on its way, the list shows the version before it.
        if let wish, next.app(wish.id)?.button == .installed { open(wish.id, until: wish.until) }
    }

    private func leave(_ id: String) {
        Task {
            try? await Task.sleep(for: Self.cardStays)
            leaving.remove(id)
            if list.app(id)?.hasUpdate != true { cards.removeAll { $0 == id } }
        }
    }

    private func downloaded(_ id: String, _ share: Double) {
        if case .moving(let before) = mapJobs[id], share > before { mapJobs[id] = .moving(share) }
    }

    /// Opens Outland on the watch, where it takes what waits for it. That changes what the watch shows, so only
    /// right after the person asked for something, with this app in front.
    private func open(_ id: String, until: Date) {
        wish = nil
        guard Date.now < until, UIApplication.shared.applicationState != .background,
              list.app(id)?.offer?.feature == Self.outland, list.app(id)?.onWatch != nil,
              shelf?.isWaitingForWatch == true else { return }
        Task { await link.openApp(id: id) }
    }

    private static func words(for error: any Error) -> String {
        switch error {
        case SourceError.unreachable: "No connection"
        case SourceError.tooNew, MapError.tooNew: "Update this app"
        case MapError.notKept: "iPhone full"
        default: "Damaged file"
        }
    }

    // MARK: The list, kept

    private struct KeptList: Codable {
        struct App: Codable {
            var id: String, kind: WatchApp.Kind, name: String, version: Int?, bytes: Int, isBuiltIn: Bool
        }
        var serial: String, list: [App], freeBytes: Int, freePlaces: Int

        var apps: WatchApps {
            WatchApps(apps: list.map {
                WatchApp(id: $0.id, kind: $0.kind, name: $0.name, version: $0.version, bytes: $0.bytes,
                         isBuiltIn: $0.isBuiltIn)
            }, freeBytes: freeBytes, freePlaces: freePlaces)
        }
    }

    private func keep(_ apps: WatchApps) {
        guard let cache, let serial else { return }
        let kept = apps.apps.map {
            KeptList.App(id: $0.id, kind: $0.kind, name: $0.name, version: $0.version, bytes: $0.bytes,
                         isBuiltIn: $0.isBuiltIn)
        }
        let whole = KeptList(serial: serial, list: kept, freeBytes: apps.freeBytes, freePlaces: apps.freePlaces)
        try? JSONEncoder().encode(whole).write(to: cache, options: .atomic)
    }
}
