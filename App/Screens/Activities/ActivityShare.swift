import AppCore
import ScreenData
import SwiftUI
import UniformTypeIdentifiers
import WatchData

/// The activity as a GPX file with times and heart rate, made when another app takes it.
struct ActivityFile: Transferable {
    var name: String
    var recording: @Sendable () async -> Activity?

    private struct Gone: Error {}

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(importedAs: "com.topografix.gpx")) { file in
            let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""
            guard let activity = await file.recording(), let data = GPX.data(of: activity, named: file.name, creator: app)
            else { throw Gone() }
            let name = file.name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
            let url = URL.temporaryDirectory.appending(path: "\(name).gpx")
            try data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

/// The activity as a picture, 1080 by 1350, drawn when another app takes it.
struct ActivityPicture: Transferable {
    var page: ActivityPage
    var name: String
    var date: String
    var words: Words
    var colorScheme: ColorScheme

    private struct Undrawn: Error {}

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in
            guard let data = await picture.draw() else { throw Undrawn() }
            return data
        }
    }

    @MainActor
    private func draw() async -> Data? {
        let map = page.hasRoute ? await RouteMap.ready(id: page.row.id, route: page.route, colorScheme: colorScheme) : nil
        let renderer = ImageRenderer(content: ActivityPoster(picture: self, map: map)
            .environment(\.colorScheme, colorScheme).environment(\.dynamicTypeSize, .large))
        renderer.scale = 3
        return renderer.uiImage?.pngData()
    }
}

private struct ActivityPoster: View {
    var picture: ActivityPicture
    var map: UIImage?

    var body: some View {
        let page = picture.page, words = picture.words, row = page.row
        let layout = ActivityLayout.page(286)
        VStack(spacing: 0) {
            Text(picture.name).font(.figure(26, .semibold)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(picture.date).font(.system(size: 14)).foregroundStyle(Color.ink2).padding(.top, 2)
            ZStack {
                ActivityBars(bars: page.bars(144), layout: layout)
                if page.hasRoute {
                    RouteMap(id: row.id, route: page.route, dot: nil, size: layout.map, ready: map)
                } else {
                    HeartInRing(row: row)
                }
            }
            .frame(width: layout.size, height: layout.size).padding(.top, 16)
            HStack(alignment: .top, spacing: 8) {
                if let distance = row.distance { NamedFigure(value: words.distance(distance), name: "Distance") }
                NamedFigure(value: words.length(row.length), name: "Time")
                if page.hasRoute, let climb = row.climb {
                    NamedFigure(value: words.height(Double(climb)), name: "Climb")
                } else if let heart = row.averageHeart {
                    NamedFigure(value: "\(heart)", name: "Avg heart rate")
                }
            }
            .padding(.top, 16)
            Spacer(minLength: 0)
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.ink3)
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(width: 360, height: 450).background(Color.ground)
    }
}
