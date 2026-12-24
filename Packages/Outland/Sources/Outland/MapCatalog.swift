import AppSources
import Foundation

/// A map to download.
public struct OfferedMap: Equatable, Sendable, Identifiable {
    /// The same as `MapInfo.id` once it is here.
    public var id: String
    public var name: String
    public var region: String
    /// The day it was made, `2026-12-23`.
    public var made: String
    public var bounds: MapBounds
    public var file: RemoteFile
}

/// The maps on offer, a list at the address in `OfferedApp.maps`. The format: README.
public struct MapCatalog: Equatable, Sendable {
    public var maps: [OfferedMap]

    private struct Format: Decodable { var format: Int }

    private struct Written: Decodable {
        struct Map: Decodable {
            var id: String, name: String, region: String?, made: String?, bounds: [Double], url: String, bytes: Int, sha256: String
        }
        var maps: [Map]
    }

    public init(from address: URL, over web: any Web) async throws {
        guard let data = try? await web.content(of: address) else { throw SourceError.unreachable }
        try self.init(data, from: address)
    }

    init(_ data: Data, from address: URL) throws(SourceError) {
        guard let format = try? JSONDecoder().decode(Format.self, from: data) else { throw .notASource }
        guard format.format == 1 else { throw .tooNew }
        guard let written = try? JSONDecoder().decode(Written.self, from: data) else { throw .notASource }
        maps = written.maps.compactMap { map in
            guard map.bounds.count == 4, let url = URL(string: map.url, relativeTo: address)?.absoluteURL else { return nil }
            let bounds = MapBounds(south: map.bounds[0], west: map.bounds[1], north: map.bounds[2], east: map.bounds[3])
            return OfferedMap(id: map.id, name: map.name, region: map.region ?? "", made: map.made ?? "", bounds: bounds,
                              file: RemoteFile(url: url, bytes: map.bytes, sha256: map.sha256))
        }
    }

    /// Every word has to start a word of the name or the region. Nothing typed: all of them.
    public func search(_ text: String) -> [OfferedMap] {
        let wanted = Self.words(text)
        return maps.filter { map in
            let words = Self.words(map.name + " " + map.region)
            return wanted.allSatisfy { want in words.contains { $0.hasPrefix(want) } }
        }
    }

    /// The newer version of a map on the shelf, nil when there is none. One made here may have the same name and be another.
    public func update(of map: MapInfo) -> OfferedMap? {
        map.isOwn ? nil : maps.first { $0.name == map.name && $0.region == map.region && $0.id != map.id && $0.made >= map.made }
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

public extension MapShelf {
    /// Downloads a map and takes it in. `progress` gets a share that never falls. Cancel the task to stop.
    @discardableResult
    func get(_ map: OfferedMap, over web: any Web = URLSessionWeb(),
             progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> MapInfo {
        let file = try await map.file.download(over: web, progress: progress)
        defer { try? FileManager.default.removeItem(at: file) }  // still there only when it was refused
        return try add(file)
    }
}
