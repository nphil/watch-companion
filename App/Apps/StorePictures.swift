import ImageIO
import UIKit
#if canImport(FoundationNetworking)
import FoundationNetworking  // Linux
#endif

/// The pictures of the maker's store, for apps no source has one of. What was found stays on this iPhone, scaled down,
/// so it is there at once the next time and without a connection.
@MainActor
final class StorePictures {
    /// 176 points at 3x, the largest an app is shown.
    nonisolated private static let side = 528
    /// An app the store did not know is asked about again after this long.
    nonisolated private static let askAgain: TimeInterval = 7 * 24 * 3600

    private let store: AppStoreAddresses
    private let folder = URL.cachesDirectory.appending(path: "app-pictures", directoryHint: .isDirectory)
    private let kept = NSCache<NSString, UIImage>()
    private var asking: [String: Task<UIImage?, Never>] = [:]

    init(_ store: AppStoreAddresses) {
        self.store = store
    }

    /// The picture, if this iPhone has it already.
    func ready(_ id: String) -> UIImage? {
        if let image: UIImage = kept.object(forKey: id as NSString) { return image }
        // Only an ID the store can be asked about may name a file.
        guard store.about(id) != nil,
              let image = UIImage(contentsOfFile: folder.appending(path: id).path(percentEncoded: false))
        else { return nil }
        kept.setObject(image, forKey: id as NSString)
        return image
    }

    /// The picture, asked from the store if need be. Nil when it has none, or could not be reached.
    func picture(_ id: String) async -> UIImage? {
        if let image: UIImage = ready(id) { return image }
        let task: Task<UIImage?, Never> = asking[id] ?? ask(id)
        asking[id] = task
        let image: UIImage? = await task.value
        asking[id] = nil
        if let image { kept.setObject(image, forKey: id as NSString) }
        return image
    }

    private func ask(_ id: String) -> Task<UIImage?, Never> {
        let store = store, folder = folder
        return Task { await Self.fetch(id, from: store, into: folder) }
    }

    nonisolated private static func fetch(_ id: String, from store: AppStoreAddresses, into folder: URL) async -> UIImage? {
        guard let about: URL = store.about(id) else { return nil }
        let file = folder.appending(path: id)
        let unknown = file.appendingPathExtension("unknown")
        let changed = try? unknown.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if let changed, -changed.timeIntervalSinceNow < askAgain { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A throw is no real answer: nothing is remembered, and the next look asks again.
        do {
            guard let answer: Data = try await get(about),
                  let address: URL = try store.picture(id, answer),
                  let bytes: Data = try await get(address)
            else {
                try? Data().write(to: unknown)
                return nil
            }
            guard let image: UIImage = shrink(bytes) else { return nil }
            try? data(of: image)?.write(to: file, options: .atomic)
            try? FileManager.default.removeItem(at: unknown)
            return image
        } catch {
            return nil
        }
    }

    /// Nil when the store says it has no such thing.
    nonisolated private static func get(_ url: URL) async throws -> Data? {
        let (data, response) = try await URLSession.shared.data(from: url)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 404, 410, 418: return nil
        default: throw URLError(.badServerResponse)
        }
    }

    nonisolated private static func shrink(_ data: Data) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }

    /// As a photo where it can be, else with its see-through parts.
    nonisolated private static func data(of image: UIImage) -> Data? {
        let opaque: [CGImageAlphaInfo] = [.none, .noneSkipFirst, .noneSkipLast]
        guard let alpha = image.cgImage?.alphaInfo, opaque.contains(alpha) else { return image.pngData() }
        return image.jpegData(compressionQuality: 0.85)
    }
}
