import Foundation
import Testing
import WatchLink
@testable import AppSources

struct AppShopTests {
    @Test func readsASource() async throws {
        let street = Street(), shop = try street.shop()
        street.publish([("0.3", appFile()), ("0.2", appFile(size: 400))])
        let source = try await shop.add("  apps.example/list.json\n")
        #expect(source.name == "Mine" && source.icon?.absoluteString == "https://apps.example/icon.png")
        #expect(source.apps.map(\.id) == [outland], "an ID that is none is left out")
        let app = try #require(source.apps.first)
        #expect(app.maker == "Mine" && app.feature == "outland" && app.maps?.absoluteString == "https://apps.example/maps/list.json")
        #expect(app.faces?.absoluteString == "https://apps.example/faces/list.json")
        #expect(app.pictures.map(\.absoluteString) == ["https://apps.example/a.png", "https://other.example/b.png"])
        #expect(app.newest(for: 4585)?.version.name == "0.3")
        #expect(app.newest(for: 4585)?.file.url.absoluteString == "https://apps.example/outland/0.3.bin")
        #expect(app.newest(for: 1) == nil && app.newest(for: nil) == nil, "nothing for another watch")
        try await shop.add(Street.address)
        #expect(await shop.sources.count == 1)
        await shop.remove(source.address)
        #expect(await shop.sources.isEmpty)
    }

    @Test(arguments: [("git.example/me/apps", "https://git.example/me/apps/raw/branch/HEAD/list.json"),
                      ("https://github.com/me/apps/", "https://raw.githubusercontent.com/me/apps/HEAD/list.json"),
                      ("a.example/deep/down/here?x=1", "https://a.example/deep/down/here/list.json")])
    func findsTheListBehindAPage(link: String, list: String) async throws {
        let street = Street(), shop = try street.shop()
        for page in ["https://git.example/me/apps", "https://github.com/me/apps/", "https://a.example/deep/down/here?x=1"] {
            street.web.put(page, Data("<html>Hello</html>".utf8))
        }
        street.web.put(list, Data(#"{"format":1,"name":"Mine","apps":[]}"#.utf8))
        #expect(try await shop.add(link).address.absoluteString == list)
        try await shop.add(link)
        #expect(await shop.sources.count == 1)
    }

    @Test func saysWhatIsWrongWithALink() async throws {
        let street = Street(), shop = try street.shop()
        street.web.put("https://a.example/page", Data("<html>Hello</html>".utf8))
        street.web.put("https://a.example/new", Data(#"{"format":2,"catalogue":{}}"#.utf8))
        street.web.put("https://a.example/half", Data(#"{"format":1,"name":"x"}"#.utf8))
        for (link, error) in [("", SourceError.badLink), ("ftp://a.example", .badLink), ("two words", .badLink),
                              ("b.example", .unreachable), ("a.example/page", .notASource),
                              ("a.example/half", .notASource), ("a.example/new", .tooNew)] {
            await #expect(throws: error) { try await shop.add(link) }
        }
        #expect(await shop.sources.isEmpty)
    }

    @Test func bringsAnAppToTheWatch() async throws {
        let street = Street(), shop = try street.shop(), file = appFile()
        street.publish([("0.3", file)])
        let app = try #require(try await shop.add(Street.address).apps.first)
        await shop.get(app, for: 4585)
        _ = await street.wait(shop) { _ in street.hands.got.withLock { !$0.isEmpty } }
        #expect(street.hands.got.withLock { $0 } == [AppPackage(id: outland, bytes: [UInt8](file))])
        var last = 0.0
        for share in [0, 0.5, 0.3, 1] {
            await shop.heard(.sending(id: outland, share))
            guard case .moving(let now)? = await shop.progress[outland] else { Issue.record("not moving"); return }
            #expect(now >= last && now >= 0.2 && now <= 1)
            last = now
        }
        #expect(last == 1)
        await shop.heard(.installed(id: outland))
        #expect(await shop.progress[outland] == .installed && street.kept == 0)
        await shop.heard(.failed(id: outland, .interrupted))
        #expect(await shop.progress[outland] == .installed, "over is over")
    }

    /// Out of reach, closed and opened again, lost halfway: it goes by itself in the end.
    @Test func waitsForTheWatch() async throws {
        let street = Street(isThere: false)
        street.publish([("0.3", appFile())])
        let first = try street.shop()
        let app = try #require(try await first.add(Street.address).apps.first)
        await first.get(app, for: 4585)
        #expect(await street.wait(first) { $0 == .waitingForWatch } == .waitingForWatch)

        let shop = try street.shop()
        #expect(await shop.progress[outland] == .waitingForWatch)
        #expect(await shop.sources.count == 1)
        street.hands.isThere.withLock { $0 = true }
        await shop.watchIsReady()
        await shop.heard(.sending(id: outland, 0.4))
        await shop.heard(.failed(id: outland, .interrupted))
        #expect(await shop.progress[outland] == .waitingForWatch)
        await shop.watchIsReady()
        #expect(street.hands.got.withLock { $0.count } == 2)
        await shop.heard(.installed(id: outland))
        #expect(await shop.progress[outland] == .installed)
        await shop.watchIsReady()
        #expect(street.hands.got.withLock { $0.count } == 2, "nothing left to send")
    }

    @Test func neverSendsAWrongFile() async throws {
        let street = Street(), shop = try street.shop()
        street.publish([("0.3", appFile())], sha: String(repeating: "0", count: 64))
        await shop.get(try #require(try await shop.add(Street.address).apps.first), for: 4585)
        #expect(await street.wait(shop) { $0 == .failed(.source(.damaged)) } == .failed(.source(.damaged)))

        for file in [appFile(String(repeating: "a", count: 32)), Data("no app".utf8)] {
            street.publish([("0.4", file)])
            await shop.get(try #require(try await shop.add(Street.address).apps.first), for: 4585)
            #expect(await street.wait(shop) { $0 == .failed(.wrongFile) } == .failed(.wrongFile))
        }
        street.publish([("0.5", appFile())])
        let app = try #require(try await shop.add(Street.address).apps.first)
        street.web.pages.withLock { $0["https://apps.example/outland/0.5.bin"] = nil }
        await shop.get(app, for: 4585)
        #expect(await street.wait(shop) { $0 == .failed(.source(.unreachable)) } == .failed(.source(.unreachable)))
        #expect(street.hands.got.withLock { $0.isEmpty } && street.kept == 0)
    }

    @Test func saysWhyTheWatchDidNotTakeIt() async throws {
        let street = Street(), shop = try street.shop()
        street.publish([("0.3", appFile())])
        await shop.get(try #require(try await shop.add(Street.address).apps.first), for: 4585)
        _ = await street.wait(shop) { _ in street.hands.got.withLock { !$0.isEmpty } }
        await shop.heard(.failed(id: outland, .noRoom))
        #expect(await shop.progress[outland] == .failed(.watch(.noRoom)) && street.kept == 0)
    }

    @Test func canBeCancelled() async throws {
        let street = Street(isThere: false), shop = try street.shop()
        street.publish([("0.3", appFile())])
        let app = try #require(try await shop.add(Street.address).apps.first)
        street.web.holds.withLock { $0 = true }
        await shop.get(app, for: 4585)
        #expect(await street.wait(shop) { $0 == .moving(0.1) } != nil)
        await shop.cancel(outland)
        street.web.holds.withLock { $0 = false }
        try await Task.sleep(for: .milliseconds(50))
        #expect(await shop.progress[outland] == nil && street.kept == 0)

        await shop.get(app, for: 4585)
        _ = await street.wait(shop) { $0 == .waitingForWatch }
        await shop.cancel(outland)
        await shop.watchIsReady()
        #expect(await shop.progress[outland] == nil && street.kept == 0)
        #expect(street.hands.cancelled.withLock { $0 } == [outland] && street.hands.got.withLock { $0.isEmpty })
    }

    @Test func saysWhenASourceDoesNotAnswer() async throws {
        let street = Street(), shop = try street.shop()
        #expect(await shop.refresh(), "nothing to read")
        street.publish([("0.3", appFile())])
        try await shop.add(Street.address)
        #expect(await shop.refresh())
        let known = await shop.sources
        street.web.pages.withLock { $0 = [:] }
        let isRead = await shop.refresh()
        #expect(!isRead)
        #expect(await shop.sources == known && known.count == 1)
    }

    @Test func findsUpdatesByTheSizeOfTheFile() async throws {
        let street = Street(), shop = try street.shop()
        street.publish([("0.3", appFile()), ("0.2", appFile(size: 400))])
        let app = try #require(try await shop.add(Street.address).apps.first)
        func onWatch(_ bytes: Int) -> [WatchApp] { [WatchApp(id: outland, kind: .app, name: "Outland", bytes: bytes)] }
        #expect(await shop.updates(for: onWatch(532), on: 4585).isEmpty)
        #expect(app.version(of: onWatch(432)[0], on: 4585)?.name == "0.2")
        #expect(await shop.updates(for: onWatch(432), on: 4585).map(\.id) == [outland])
        #expect(await shop.updates(for: onWatch(812_492), on: 4585).map(\.id) == [outland], "put there by other means")
        #expect(await shop.updates(for: onWatch(432), on: 1).isEmpty)
        #expect(await shop.updates(for: [], on: 4585).isEmpty)

        await shop.updateByItself(onWatch(432), on: 4585)
        #expect(await shop.progress.isEmpty, "not unless asked")
        await shop.set(app.maps!.deletingLastPathComponent().deletingLastPathComponent().appending(path: "list.json"), isAutomatic: true)
        await shop.refresh()
        #expect(await shop.sources.first?.isAutomatic == true)
        await shop.updateByItself(onWatch(432), on: 4585)
        _ = await street.wait(shop) { _ in street.hands.got.withLock { !$0.isEmpty } }
        #expect(street.hands.got.withLock { $0.count } == 1)
    }
}
