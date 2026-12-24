import AppCore
import Foundation
import WatchLink

/// What is in a file that was opened, shared or picked.
enum OpenedFile: Sendable {
    /// `file` when the watch takes its bytes as they are.
    case route(Route, file: [UInt8]?)
    case workout(Workout)
    case unreadable(OutgoingFile.Kind)

    /// Told by what is in it. A file without a name of its own takes the file's.
    @concurrent
    static func read(_ url: URL, _ routes: RouteFiles?, _ workouts: WorkoutFiles?) async -> OpenedFile {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            // A file another app handed over is a copy of ours, and has served.
            if url.deletingLastPathComponent().lastPathComponent == "Inbox" {
                try? FileManager.default.removeItem(at: url)
            }
            if isScoped { url.stopAccessingSecurityScopedResource() }
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= 60_000_000, let data = try? Data(contentsOf: url) else { return .unreadable(.route) }
        let name = url.deletingPathExtension().lastPathComponent
        guard data.dropFirst(8).prefix(4).elementsEqual(".FIT".utf8) else {
            guard var route = RouteReader.route(data) else { return .unreadable(.route) }
            if route.name.isEmpty { route.name = name }
            return .route(route, file: nil)
        }
        let bytes = [UInt8](data)
        if let workouts, workouts.claims(bytes) {
            guard var workout = workouts.read(bytes) else { return .unreadable(.workout) }
            if workout.name.isEmpty { workout.name = name }
            return .workout(workout)
        }
        guard var route = routes?.read(bytes) else { return .unreadable(.route) }
        if route.name.isEmpty { route.name = name }
        return .route(route, file: bytes)
    }
}
