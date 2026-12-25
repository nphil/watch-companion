import AppSources
import Foundation
import Testing
import WatchLink
@testable import AppCore

private let watchNumber = 7
private let known = String(repeating: "a", count: 32)
private let unknown = String(repeating: "b", count: 32)

/// A source with one app: version 2 of 2000 bytes, version 1 of 1000.
private func source() throws -> AppSource {
    func version(_ name: String, _ bytes: Int) -> [String: Any] {
        ["name": name, "date": "", "notes": "", "files": [
            ["watches": [watchNumber], "file": ["url": "https://example.invalid/\(name)", "bytes": bytes, "sha256": ""]],
        ]]
    }
    let app: [String: Any] = ["id": known, "kind": "app", "name": "Lantern", "maker": "Someone", "about": "",
                              "pictures": [String](), "versions": [version("2", 2000), version("1", 1000)]]
    let list: [String: Any] = ["address": "https://example.invalid/list.json", "name": "Mine", "apps": [app],
                               "isAutomatic": false]
    return try JSONDecoder().decode(AppSource.self, from: JSONSerialization.data(withJSONObject: list))
}

private func list(_ apps: [WatchApp], progress: [String: AppProgress] = [:], product: Int? = watchNumber) throws -> AppList {
    AppList(watch: WatchApps(apps: apps, freeBytes: 0, freePlaces: 1), sources: [try source()], progress: progress,
            product: product)
}

private func app(_ id: String, bytes: Int, isBuiltIn: Bool = false) -> WatchApp {
    WatchApp(id: id, kind: .app, name: "On the watch", bytes: bytes, isBuiltIn: isBuiltIn)
}

@Test func anAppPutThereByHandIsKnownByItsSize() throws {
    let current = try list([app(known, bytes: 2000)])
    #expect(current.installed.first?.button == .installed)
    #expect(current.updates.isEmpty)
    #expect(try list([app(known, bytes: 1000)]).updates.first?.button == .update)
    // A size no source offers: put there by other means.
    #expect(try list([app(known, bytes: 1234)]).updates.count == 1)
}

@Test func anAppNoSourceKnowsIsListedAndLeftAlone() throws {
    let apps = try list([app(unknown, bytes: 500), app(known, bytes: 2000, isBuiltIn: true)])
    #expect(apps.installed.map(\.id) == [unknown])
    #expect(apps.installed.first?.button == .installed)
    #expect(apps.installed.first?.name == "On the watch")
    #expect(apps.updates.isEmpty)
}

@Test func anAppTheWatchListsTwiceIsShownOnce() throws {
    var second = app(known, bytes: 1000)
    second.kind = .widget
    let apps = try list([app(known, bytes: 1000), app(unknown, bytes: 500), second])
    #expect(apps.installed.map(\.id).sorted() == [known, unknown])
    #expect(apps.updates.map(\.id) == [known])
}

@Test func theButtonFollowsTheWayToTheWatch() throws {
    #expect(try list([]).app(known)?.button == .get)
    #expect(try list([], progress: [known: .moving(0.5)]).app(known)?.button == .moving(0.5))
    #expect(try list([], progress: [known: .failed(.watch(.noRoom))]).app(known)?.button == .failed(.watch(.noRoom)))
    #expect(try list([], progress: [known: .failed(.watch(.cancelled))]).app(known)?.button == .get)
    // Installed earlier and deleted since: it can be got again.
    #expect(try list([], progress: [known: .installed]).app(known)?.button == .get)
    // Nothing is offered for a watch nothing is built for.
    #expect(try list([], product: 8).app(known)?.button == nil)
}
