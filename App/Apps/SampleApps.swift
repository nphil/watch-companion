import AppSources
import Foundation
import Outland
import ScreenData
import WatchLink

/// Made-up apps, sources and maps, for looking around and for pictures. The shop and the shelf are the real ones; the
/// web and the watch are not.
enum SampleApps {
    static let outlandID = "0a000000000000000000000000000001"
    static let facesID = "0a000000000000000000000000000006"
    static let mine = URL(string: "https://sample.invalid/mine/list.json")!
    static let trail = URL(string: "https://sample.invalid/trail/list.json")!
    private static let maps = URL(string: "https://sample.invalid/maps/list.json")!

    /// `held`: an update of Outland stops at that share, for a picture.
    @MainActor
    static func model(_ state: SampleWatch.State, held: Double? = nil) async -> AppsModel {
        let folder = URL.temporaryDirectory.appending(path: "sample-apps", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        let web = SampleWeb(isSlow: held == nil && Show.asked.page == nil)
        let link = SampleLink(isAway: state == .away, isFresh: state == .fresh, held: held)
        let shop = try? AppShop(folder: folder.appending(path: "apps"), web: web, hands: link) { bytes in
            sizes[bytes.count].map { ($0, $0 == facesID ? WatchApp.Kind.face : .app) }
        }
        _ = try? await shop?.add(mine.absoluteString)
        _ = try? await shop?.add(trail.absoluteString)
        let shelf = try? MapShelf(folder: folder.appending(path: "maps"), room: 1_000_000)
        if let shelf { await fill(shelf, over: web) }
        link.shelf = shelf
        let model = AppsModel(shop: shop, shelf: shelf, web: web, link: link, cache: nil,
                              around: shelf.map { around($0, over: web) }) { _, _ in }
        link.model = model
        model.meet(serial: "sample", product: watchNumber)
        model.heard(.list(link.apps))
        await model.read()
        return model
    }

    static let watchNumber = 1
    /// The watch's half of the faces is called like this app.
    static var brand: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "" }

    /// The size of each sample file tells which app it is.
    private static let sizes = [
        480_000: outlandID, 60_000: "0a000000000000000000000000000002", 40_000: "0a000000000000000000000000000003",
        110_000: "0a000000000000000000000000000004", 90_000: "0a000000000000000000000000000005",
        70_000: facesID,
    ]

    /// No location is read: "making" takes the last map of the made-up source, which then is the land along every route.
    /// `-page around.40` and `-page routemap.40` stop at that share, `-page aroundoff` is refused.
    private static func around(_ shelf: MapShelf, over web: SampleWeb) -> MapAround {
        let isRefused = Show.asked.page == "aroundoff"
        let held = ["around", "routemap"].contains(Show.asked.page) ? Show.asked.value.map { $0 / 100 } : nil
        return MapAround {
            if isRefused { throw AroundFailure.notAllowed }
            return (0, 0)
        } make: { _, _, share in
            if let held {
                share(held)
                try await Task.sleep(for: .seconds(3600))
            }
            guard let map = try await MapCatalog(from: maps, over: web).maps.last else { throw AroundFailure.noData }
            try await shelf.get(map, over: web, progress: share)
        } land: { _ in
            let made = shelf.maps.filter { $0.id == madeMap }
            return RouteLand(maps: made, missing: made.isEmpty ? [MapPlace(latitude: 0, longitude: 0)] : [])
        }
    }

    private static let madeMap = "1f000004"

    private static func fill(_ shelf: MapShelf, over web: SampleWeb) async {
        guard let catalog = try? await MapCatalog(from: maps, over: web) else { return }
        for map in catalog.maps.prefix(2) { _ = try? await shelf.get(map, over: web) }
        // The watch holds the first one completely.
        guard let first = shelf.maps.first?.id else { return }
        let plan = "https://\(MapShelf.host)/1/plan?size=6000&used=800000&have=\(first).999&routes=&app=11"
        _ = shelf.answer(WebRequest(id: 0, address: plan))
    }

    // MARK: What the sample web serves

    static func list(_ url: URL) -> String? {
        switch url {
        case mine: mineList
        case trail: trailList
        case maps: mapList
        default: nil
        }
    }

    private static let mineList = """
    {"format": 1, "name": "My apps", "apps": [
      {"id": "\(outlandID)", "name": "Outland", "about": "Trail maps, compass and routes without phone signal.",
       "feature": "outland", "maps": "../maps/list.json", "versions": [
        {"version": "1.5", "notes": "Earlier turn alerts, faster map.", "files": [
          {"watches": [1], "url": "480000.app", "bytes": 480000, "sha256": "baf1862a3e57a773bc10ba4920cffaa69d698720cf8c6ae105ae307533ba5a29"}]},
        {"version": "1.4", "files": [
          {"watches": [1], "url": "470000.app", "bytes": 470000, "sha256": "042414593b1955a7f346776df50e949525d8fa37d5af147250757f7cc956a13c"}]}]},
      {"id": "0a000000000000000000000000000002", "name": "Sundial", "about": "Shows how much daylight is left.",
       "versions": [{"version": "2.1", "files": [
          {"watches": [1], "url": "60000.app", "bytes": 60000, "sha256": "0946e2eb0fb9ea7ddd935efd1922bc7d1f27101c69ce6d2f5145c7ee28f1b6ba"}]}]},
      {"id": "\(facesID)", "name": "\(brand)", "about": "Shows the faces you choose here.", "kind": "face",
       "feature": "faces", "versions": [{"version": "1.0", "files": [
          {"watches": [1], "url": "70000.app", "bytes": 70000, "sha256": "f51b279903037b37ea1828a1021499995718d38016cad6c0da30962a41be052f"}]}]}
    ]}
    """

    private static let trailList = """
    {"format": 1, "name": "Trail tools", "apps": [
      {"id": "0a000000000000000000000000000003", "name": "Camp Timer", "about": "Two timers for camp cooking.",
       "versions": [{"version": "1.0", "files": [
          {"watches": [1], "url": "40000.app", "bytes": 40000, "sha256": "e7e2dcff542de95352682dc186432e98f0188084896773f1973276b0577d5305"}]}]},
      {"id": "0a000000000000000000000000000004", "name": "Pace Band", "kind": "field",
       "about": "Your pace now and over ten minutes.", "versions": [{"version": "3.2", "files": [
          {"watches": [1], "url": "110000.app", "bytes": 110000, "sha256": "92321c519ac82edddc30f8b1b301aa42966217db7a303d58e6de196486d0fba4"}]}]},
      {"id": "0a000000000000000000000000000005", "name": "Tideline", "kind": "widget",
       "about": "The next high and low tide.", "versions": [{"version": "1.3", "files": [
          {"watches": [1], "url": "90000.app", "bytes": 90000, "sha256": "958749651d67b7f935648ba3457e50047e20e2fe965a87f459334d4bde823246"}]}]}
    ]}
    """

    private static let mapList = """
    {"format": 1, "maps": [
      {"id": "1f000001", "name": "Fern Valley", "region": "North Range", "bounds": [0, 0, 1, 1],
       "made": "2026-12-01", "url": "1.outmap", "bytes": 802232, "sha256": "4a8137d03ef0b95c81551f8eb185d5e3e19b4f36f31e2b13cb2651152d8ef04a"},
      {"id": "1f000002", "name": "Otter Lakes", "region": "North Range", "bounds": [0, 0, 1, 1],
       "made": "2026-12-01", "url": "2.outmap", "bytes": 402200, "sha256": "62b2995fa6949ce9f3fab2994714103eff241a42e221a15acdfc5d153d0724c6"},
      {"id": "1f000003", "name": "Copper Ridge", "region": "South Range", "bounds": [0, 0, 1, 1],
       "made": "2026-12-01", "url": "3.outmap", "bytes": 602217, "sha256": "f160548209af16a0337fae1d9fd17f530c5ae1cda55b8379aaabf07b62a1eda8"},
      {"id": "1f000004", "name": "Granite Pass", "region": "South Range", "bounds": [0, 0, 1, 1],
       "made": "2026-12-01", "url": "4.outmap", "bytes": 302193, "sha256": "15b252cc4f8d4f29d9783a3fddda4457bed2135b02aac37ff42644d7021ed74f"}
    ]}
    """

    /// The made-up files: an app is so many zero bytes; a map is the smallest file `MapShelf` takes.
    static func file(_ name: String) -> Data? {
        let parts = name.split(separator: ".")
        guard parts.count == 2, let number = Int(parts[0]) else { return nil }
        if parts[1] == "app" { return Data(count: number) }
        switch number {
        case 1: return map("Fern Valley", "North Range", number, across: 4, down: 4)
        case 2: return map("Otter Lakes", "North Range", number, across: 4, down: 2)
        case 3: return map("Copper Ridge", "South Range", number, across: 4, down: 3)
        case 4: return map("Granite Pass", "South Range", number, across: 2, down: 3)
        default: return nil
        }
    }

    private static func map(_ name: String, _ region: String, _ number: Int, across: Int, down: Int) -> Data {
        let about = Data("""
        {"name":"\(name)","region":"\(region)","made":"2026-12-01","bbox":[0,0,1,1],"look":[0,0,14],"credits":["Sample map data"]}
        """.utf8)
        var file = Data("OUTL".utf8)
        func put(_ value: Int, _ size: Int) {
            for shift in (0..<size).reversed() { file.append(UInt8(truncatingIfNeeded: value >> (8 * shift))) }
        }
        put(0x0100, 2)
        put(2, 2)
        put(0x1f00_0000 + number, 4)
        put(about.count, 4)
        file.append(about)
        for (zoom, width, height) in [(14, 1, 1), (15, across, down)] {
            put(zoom << 8, 2)
            put(0, 4)
            put(width, 2)
            put(height, 2)
        }
        var end = 0
        for size in [2000] + Array(repeating: 50_000, count: across * down) {
            end += size
            put(end, 4)
        }
        file.append(Data(count: end))
        return file
    }
}

private struct SampleWeb: Web {
    /// Downloads take a moment, so that the bar is seen.
    let isSlow: Bool

    func content(of url: URL) async throws -> Data {
        guard let text = SampleApps.list(url) else { throw URLError(.cannotFindHost) }
        return Data(text.utf8)
    }

    func file(from url: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> URL {
        guard let data = SampleApps.file(url.lastPathComponent) else { throw URLError(.fileDoesNotExist) }
        if isSlow {
            for step in 1...5 {
                try await Task.sleep(for: .milliseconds(120))
                progress(data.count * step / 5)
            }
        }
        let place = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try data.write(to: place)
        return place
    }
}

/// The made-up watch's apps. Tideline never fits, so that a failure can be seen.
@MainActor
private final class SampleLink: AppsLink {
    weak var model: AppsModel?
    var shelf: MapShelf?
    private(set) var apps: WatchApps
    private let isAway: Bool
    private let held: Double?
    private var installs: [String: Task<Void, Never>] = [:]

    /// A fresh watch has no apps yet.
    init(isAway: Bool, isFresh: Bool, held: Double?) {
        (self.isAway, self.held) = (isAway, held)
        let made: [(Int, String, Int)] = isFresh ? [] : [
            (1, "Outland", 470_000), (2, "Sundial", 60_000), (3, "Camp Timer", 40_000), (4, "Pace Band", 110_000),
            (6, SampleApps.brand, 70_000), (9, "Breadcrumbs", 75_000),
        ]
        apps = WatchApps(apps: made.map { number, name, bytes in
            WatchApp(id: "0a00000000000000000000000000000\(number)", kind: number == 6 ? .face : .app, name: name, bytes: bytes)
        }, freeBytes: 20_600_000, freePlaces: 20)
    }

    func install(_ app: AppPackage) async -> Bool {
        guard !isAway else { return false }
        installs[app.id] = Task { await arrive(app) }
        return true
    }

    func cancelInstall(id: String) async {
        installs.removeValue(forKey: id)?.cancel()
    }

    func askApps() async {
        model?.heard(.list(apps))
    }

    func removeApp(_ app: WatchApp) async -> Bool {
        guard !isAway else { return false }
        apps.apps.removeAll { $0.id == app.id }
        apps.freeBytes += app.bytes
        model?.heard(.removed(id: app.id))
        return true
    }

    /// Outland opens and takes what waits for it, unless a picture holds that on its way.
    func openApp(id: String) async {
        guard Show.asked.value == nil else { return }
        try? await Task.sleep(for: .seconds(1.5))
        shelf?.pretendLoaded()
    }

    private func arrive(_ app: AppPackage) async {
        if let held { return model?.heard(.sending(id: app.id, held)) ?? () }
        for step in 1...20 {
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            if app.bytes.count == 90_000, step == 8 {
                model?.heard(.failed(id: app.id, .noRoom))
                return
            }
            model?.heard(.sending(id: app.id, Double(step) / 20))
        }
        installs[app.id] = nil
        let kept = apps.apps.first { $0.id == app.id }
        let name = model?.list.app(app.id)?.name ?? kept?.name ?? ""
        apps.freeBytes -= app.bytes.count - (kept?.bytes ?? 0)
        apps.apps.removeAll { $0.id == app.id }
        apps.apps.append(WatchApp(id: app.id, kind: app.id == SampleApps.facesID ? .face : .app, name: name, bytes: app.bytes.count))
        model?.heard(.list(apps))
        model?.heard(.installed(id: app.id))
    }
}
