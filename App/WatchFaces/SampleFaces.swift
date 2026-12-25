import AppSources
import Faces
import Foundation
import ScreenData
import WatchLink

/// The faces while someone looks around, and for pictures. The shelf is the real one; the watch that asks is not.
@MainActor
enum SampleFaces {
    private struct NoWeb: Web {
        func content(of url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }
        func file(from url: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> URL { throw URLError(.notConnectedToInternet) }
    }

    /// The face the page of one face opens in pictures: not the one on the watch.
    static let asked = "deco"
    /// The face the picture of the values of the home opens: its line can show one.
    static let askedHome = "dial"

    /// The values of a home, while someone looks around.
    private static let home = [
        FaceHome(id: "garage", name: "Garage", text: "Closed"), FaceHome(id: "inside", name: "Inside", text: "68°"),
        FaceHome(id: "alarm", name: "Alarm", text: "Armed away"), FaceHome(id: "power", name: "Power", text: "1.2 kW"),
    ]

    static func model(_ state: SampleWatch.State, apps: AppsModel?) -> FacesModel {
        let folder = URL.temporaryDirectory.appending(path: "sample-faces", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        let shelf = FaceShelf(folder: folder, builtIn: FacesModel.builtIn)
        let model = FacesModel(shelf: shelf, web: NoWeb()) { _, _ in }
        let watch = SampleFaceWatch(isSlow: Show.asked.page == "facesending", takesFaces: Show.asked.page != "facefirst")
        // `facehome.1` is the home with nothing marked.
        let isUnmarked = Show.asked.page == "facehome" && Show.asked.value == 1
        model.take(home: isUnmarked ? [] : home)
        if Show.asked.page == "facehome", !isUnmarked { shelf.set(FaceValue.home("garage"), in: "line", of: askedHome) }
        switch Show.asked.page {
        case "facefirst":
            shelf.use(asked)
        case "facesending":
            watch.ask(shelf)
            shelf.use(asked)
        default:
            guard state != .fresh else { break }
            shelf.use("contour")
            watch.ask(shelf)
            watch.ask(shelf)
        }
        model.reach(by: FacesModel.Way(hands: watch, app: { [weak apps] in apps?.app(for: AppsModel.faces)?.onWatch?.id },
                                       values: { FaceValues() }))
        model.watch(isThere: state != .away)
        if state != .away, Show.asked.page == nil { watch.live(with: model, apps) }
        return model
    }
}

/// The made-up watch takes a face at once, and asks more often than a real one: nobody looks around for five minutes.
@MainActor
private final class SampleFaceWatch: FaceHands {
    private var face = "dial.1"
    /// It never says that it shows a face: for the picture of one on its way.
    private let isSlow: Bool
    /// False until its owner picked the app's watch face on it.
    private let takesFaces: Bool

    init(isSlow: Bool, takesFaces: Bool) { (self.isSlow, self.takesFaces) = (isSlow, takesFaces) }

    func tellApp(id: String, _ options: [String: String]) async -> Bool {
        guard takesFaces else { return false }
        try? await Task.sleep(for: .seconds(0.6))
        options["face"].map(take)
        return true
    }

    func wakeApp(id: String, by way: WakeWay) async -> Bool { false }

    func options(ofApp id: String) async -> [String: String]? {
        if isSlow { try? await Task.sleep(for: .seconds(600)) }
        return ["shown": face]
    }

    func ask(_ shelf: FaceShelf) {
        let request = WebRequest(id: 0, address: "https://\(FaceShelf.host)/1/now?face=\(face)&build=1")
        if case .text(let text) = shelf.answer(request) { take(text) }
    }

    private func take(_ text: String) {
        guard let data = Data(base64Encoded: text) else { return }
        // "NF", 1, then the design: "D", its length, needs, number, and its name with its length.
        let bytes = [UInt8](data)
        guard bytes.count > 9, bytes[3] == UInt8(ascii: "D"), bytes.count >= 9 + Int(bytes[8]) else { return }
        face = "\(String(decoding: bytes[9..<9 + Int(bytes[8])], as: UTF8.self)).\(bytes[7])"
    }

    /// Asks for as long as the model is there and its watch has the app's half.
    func live(with model: FacesModel, _ apps: AppsModel?) {
        Task { [weak model, weak apps] in
            while let shelf = model?.shelf {
                if apps?.app(for: AppsModel.faces)?.onWatch != nil { ask(shelf) }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }
}
