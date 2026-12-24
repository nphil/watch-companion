import AppSources
import Foundation
import Outland
import WatchLink

// Stands in for the phone while Outland runs in the watch simulator: the same answers as in the app.
//
//     PretendPhone <folder> [map file ...]
//
// Each line of input is an address the watch asked for; the answer is one line, the status and the text. A line that
// starts with a dash does what a person does in the app: `-maps`, `-add <map file>`, `-remove <id>`,
// `-watch <id> on|off`, `-make <latitude> <longitude>`, `-route <file>` (a route as JSON; its id is the file's name
// without ending), `-routes`, `-unroute <id>`. ROOM in the environment makes the watch smaller, WEB names a folder
// that keeps what maps are made from; without it there is no web, so that no test reaches the internet by itself.
func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }
let arguments = CommandLine.arguments.dropFirst()
guard let folder = arguments.first else { fatalError("PretendPhone <folder> [map file ...]") }
let room = ProcessInfo.processInfo.environment["ROOM"].flatMap { Int($0) } ?? 9_000_000
let web: any Web = ProcessInfo.processInfo.environment["WEB"]
    .map { KeptWeb(folder: URL(filePath: $0, directoryHint: .isDirectory)) } ?? NoWeb()
let shelf = try MapShelf(folder: URL(filePath: folder, directoryHint: .isDirectory), room: room, web: web)
func add(_ path: String) throws {
    let copy = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.copyItem(at: URL(filePath: path), to: copy)
    try shelf.add(copy)
}
for path in arguments.dropFirst() { try add(path) }
while let line = readLine() {
    let words = line.split(separator: " ").map(String.init)
    switch words.first {
    case "-maps": say(shelf.maps.map { "\($0.id) \($0.info.name) \($0.state) whole=\($0.isWhole) close=\($0.hasCloseUps)" }.joined(separator: "; "))
    case "-routes": say(shelf.routes.map { "\($0.id) \($0.name) \($0.state)" }.joined(separator: "; "))
    case "-route":
        do {
            let file = URL(filePath: words.dropFirst().joined(separator: " "))
            let route = try JSONDecoder().decode(Route.self, from: Data(contentsOf: file))
            await shelf.addRoute(route, id: file.deletingPathExtension().lastPathComponent)
            say("ok")
        } catch { say("no route: \(error)") }
    case "-unroute": shelf.removeRoute(words.dropFirst().joined(separator: " ")); say("ok")
    case "-add": try add(words[1]); say("ok")
    case "-remove": shelf.remove(words[1]); say("ok")
    case "-watch": shelf.setForWatch(words[1], words[2] == "on"); say("ok")
    case "-make":
        do {
            let map = try await shelf.make(around: MapPlace(latitude: Double(words[1])!, longitude: Double(words[2])!))
            say("\(map.id) \(map.name) (\(map.region)) \(map.bytes) bytes")
        } catch { say("no map: \(error)") }
    default:
        switch shelf.answer(WebRequest(id: 0, address: line)) {
        case .text(let text), .packed(let text, _): say("200 \(text)")
        case .status(let status): say("\(status)")
        case .unreachable, .content: say("0")
        }
    }
}
