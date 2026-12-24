import Foundation
import Synchronization
import WatchLink
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
@testable import AppSources

/// The web in a dictionary.
final class FakeWeb: Web {
    let pages = Mutex<[String: Data]>([:])
    /// Downloads wait here until `letGo`.
    let holds = Mutex(false)

    func content(of url: URL) async throws -> Data {
        guard let data = pages.withLock({ $0[url.absoluteString] }) else { throw URLError(.cannotFindHost) }
        return data
    }

    func file(from url: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> URL {
        let data = try await content(of: url)
        progress(data.count / 2)
        while holds.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(5)) }
        progress(data.count)
        let place = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try data.write(to: place)
        return place
    }

    func put(_ address: String, _ data: Data) { pages.withLock { $0[address] = data } }
}

/// The link: a watch that is there or not.
final class FakeHands: AppHands {
    let isThere: Mutex<Bool>
    let got = Mutex<[AppPackage]>([])
    let cancelled = Mutex<[String]>([])

    init(isThere: Bool = true) { self.isThere = Mutex(isThere) }

    func install(_ app: AppPackage) async -> Bool {
        guard isThere.withLock({ $0 }) else { return false }
        got.withLock { $0.append(app) }
        return true
    }

    func cancelInstall(id: String) async { cancelled.withLock { $0.append(id) } }
}

let outland = "4f1d2c8a9b7e4e0d8a6c3b5f2e1d0c9b"

/// A made-up app file: its ID in front.
func appFile(_ id: String = outland, size: Int = 500) -> Data { Data(id.utf8) + Data(repeating: 7, count: size) }

/// A shop in a folder of its own, with one source that offers Outland for watch 4585.
final class Street: Sendable {
    static let address = "https://apps.example/list.json"
    let web = FakeWeb()
    let hands: FakeHands
    let folder = FileManager.default.temporaryDirectory.appending(path: "shop-\(UUID().uuidString)")

    init(isThere: Bool = true) { hands = FakeHands(isThere: isThere) }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func shop() throws -> AppShop {
        try AppShop(folder: folder, web: web, hands: hands) { bytes in
            let id = String(decoding: bytes.prefix(32), as: UTF8.self)
            return id.allSatisfy(\.isHexDigit) && id.count == 32 ? (id, .app) : nil
        }
    }

    /// Publishes versions, the newest first, each with its file.
    func publish(_ versions: [(name: String, file: Data)], sha: String? = nil) {
        let list = versions.map { version in
            web.put("https://apps.example/outland/\(version.name).bin", version.file)
            return """
            {"version":"\(version.name)","date":"2026-12-23","notes":"New","files":[{"watches":[4585,4586],
            "url":"outland/\(version.name).bin","bytes":\(version.file.count),"sha256":"\(sha ?? Self.sha(version.file))"}]}
            """
        }.joined(separator: ",")
        web.put(Self.address, Data("""
            {"format":1,"name":"Mine","icon":"icon.png","apps":[
              {"id":"4F1D2C8A-9B7E-4E0D-8A6C-3B5F2E1D0C9B","name":"Outland","kind":"app","feature":"outland","about":"Maps",
               "maps":"maps/list.json","faces":"faces/list.json","pictures":["a.png","https://other.example/b.png"],"versions":[\(list)]},
              {"id":"../../etc","name":"Nonsense","versions":[]}]}
            """.utf8))
    }

    static func sha(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// Waits until the job of an app is where it should be.
    func wait(_ shop: AppShop, for id: String = outland, until isThere: @Sendable (AppProgress?) -> Bool) async -> AppProgress? {
        for _ in 0..<400 {
            let progress = await shop.progress[id]
            if isThere(progress) { return progress }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return await shop.progress[id]
    }

    /// Files the shop keeps for the watch.
    var kept: Int {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".app") }.count
    }
}
