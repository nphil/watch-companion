import Foundation
import WatchLink

/// A list of watch apps at an address: one app or a whole collection. The format: README.
public struct AppSource: Codable, Equatable, Sendable, Identifiable {
    /// Where the list is.
    public var address: URL
    public var name: String
    public var icon: URL?
    public var apps: [OfferedApp]
    /// New versions of apps from here go to the watch by themselves.
    public var isAutomatic = false

    public var id: URL { address }
}

public struct OfferedApp: Codable, Equatable, Sendable, Identifiable {
    public struct Version: Codable, Equatable, Sendable {
        public var name: String
        /// The day it came out, `2026-12-23`.
        public var date: String
        /// What is new, for people.
        public var notes: String
        public var files: [File]
    }

    public struct File: Codable, Equatable, Sendable {
        /// The makers' numbers of the watches it runs on, `WatchIdentity.productNumber`.
        public var watches: [Int]
        public var file: RemoteFile
    }

    /// The same as in the app's file and in `WatchApp`.
    public var id: String
    public var kind: WatchApp.Kind
    public var name: String
    public var maker: String
    public var about: String
    public var icon: URL?
    public var pictures: [URL]
    /// The part of this app that works with it, for example `outland`.
    public var feature: String?
    /// The maps it offers, for an app with maps.
    public var maps: URL?
    /// The faces it can show, for a watch face that takes designs.
    public var faces: URL?
    /// The newest first.
    public var versions: [Version]

    /// The newest version for a watch, and its file.
    public func newest(for watch: Int?) -> (version: Version, file: RemoteFile)? {
        for version in versions {
            if let file = version.files.first(where: { watch.map($0.watches.contains) ?? false }) { return (version, file.file) }
        }
        return nil
    }

    /// The version an app on the watch is, told by the exact size of its file. Nil for one that did not come from here.
    public func version(of app: WatchApp, on watch: Int?) -> Version? {
        guard let watch, app.id == id else { return nil }
        return versions.first { $0.files.contains { $0.watches.contains(watch) && $0.file.bytes == app.bytes } }
    }
}

extension AppSource {
    /// The list as it is written, with addresses relative to its own.
    private struct Written: Decodable {
        struct App: Decodable {
            struct Version: Decodable {
                struct File: Decodable { var watches: [Int], url: String, bytes: Int, sha256: String }
                var version: String, date: String?, notes: String?, files: [File]
            }
            var id: String, kind: String?, name: String, maker: String?, about: String?, icon: String?
            var pictures: [String]?, feature: String?, maps: String?, faces: String?, versions: [Version]
        }
        var format: Int, name: String, icon: String?, apps: [App]
    }

    private struct Format: Decodable { var format: Int }

    /// Reads a list. An entry that makes no sense is left out; the rest counts.
    init(_ data: Data, from address: URL) throws(SourceError) {
        guard let format = try? JSONDecoder().decode(Format.self, from: data) else { throw .notASource }
        guard format.format == 1 else { throw .tooNew }
        guard let written = try? JSONDecoder().decode(Written.self, from: data) else { throw .notASource }
        let link = { (text: String?) -> URL? in text.flatMap { URL(string: $0, relativeTo: address)?.absoluteURL } }
        self.init(address: address, name: written.name, icon: link(written.icon), apps: written.apps.compactMap { app in
            let id = app.id.lowercased().filter { $0 != "-" }
            guard id.count == 32, id.allSatisfy(\.isHexDigit) else { return nil }
            let versions = app.versions.map { version in
                OfferedApp.Version(name: version.version, date: version.date ?? "", notes: version.notes ?? "",
                                   files: version.files.compactMap { file in
                    guard let url = link(file.url), file.sha256.count == 64, file.bytes > 0 else { return nil }
                    return OfferedApp.File(watches: file.watches,
                                           file: RemoteFile(url: url, bytes: file.bytes, sha256: file.sha256))
                })
            }.filter { !$0.files.isEmpty }
            return OfferedApp(id: id, kind: app.kind.flatMap(WatchApp.Kind.init) ?? .app, name: app.name,
                              maker: app.maker ?? written.name, about: app.about ?? "", icon: link(app.icon),
                              pictures: (app.pictures ?? []).compactMap(link), feature: app.feature, maps: link(app.maps),
                              faces: link(app.faces), versions: versions)
        })
    }
}
