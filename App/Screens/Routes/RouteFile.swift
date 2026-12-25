import AppCore
import SwiftUI
import UniformTypeIdentifiers
import WatchLink

/// A route as a GPX file for other apps, made when one of them takes it.
struct RouteFile: Transferable {
    var name: String
    var route: @Sendable () async -> Route?

    private struct Gone: Error {}

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(importedAs: "com.topografix.gpx")) { file in
            guard let route = await file.route() else { throw Gone() }
            let name = file.name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
            let url = URL.temporaryDirectory.appending(path: "\(name).gpx")
            let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
            try GPX.data(of: route, creator: app).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

/// In the menu of a route and of a trail.
struct ShareRoute: View {
    var file: RouteFile

    var body: some View {
        ShareLink(item: file, preview: SharePreview(file.name)) { Label("Share", systemImage: "square.and.arrow.up") }
    }
}
