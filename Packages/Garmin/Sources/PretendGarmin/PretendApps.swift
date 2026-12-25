import Foundation
import GarminLink
import WatchLink

/// The apps on the pretend watch, and the files it is sent. The list looks like the real one's (2026-12-23).
package struct PretendApps: Sendable {
    package struct Entry: Equatable, Sendable {
        package var id: [UInt8]
        package var kind: UInt64
        package var name: String
        /// 0: installed by hand.
        package var version: UInt64
        package var bytes: Int
        /// Which of the watch's own activities; nil for a store app, the highest number for one installed by hand.
        package var activity: UInt64?
    }

    package var installed: [Entry] = [
        Entry(id: Array(repeating: 1, count: 16), kind: 1, name: "Hike", version: 7, bytes: 0, activity: 17),
        Entry(id: Array(repeating: 2, count: 16), kind: 1, name: "Trails", version: 122, bytes: 105_269, activity: nil),
        Entry(id: Array(repeating: 3, count: 16), kind: 3, name: "Trio", version: 2, bytes: 59_029, activity: nil),
    ]
    package var freeBytes = 19_467_514
    package var freePlaces = 25

    /// How often it is asked for the list until a new app is in it.
    package var looksUntilListed = 2
    /// Answers with this status once when a piece starts here.
    package var complaints: [Int: UInt8] = [:]
    package var alwaysComplains = false
    package var stallsAt: Int?
    package var takesFiles = true
    package var answers = true
    /// Courses and workouts, the files a route and a workout go as: whether it takes them at all, and what it says
    /// when asked where to start.
    package var takesCourses = true
    package var takesWorkouts = true
    package var startStatus: UInt8 = 0

    /// The options of the apps, by their ID, and what one that runs makes of new ones.
    package var options: [[UInt8]: [String: String]] = [:]
    package var hears: @Sendable ([String: String]) -> [String: String] = { $0 }

    /// The apps that were told that there is news for them, by name: with hyphens.
    package private(set) var woken: [String] = []

    /// Files that arrived whole.
    package private(set) var files: [[UInt8]] = []
    package private(set) var opened: [String] = []
    private var incoming: (size: Int, bytes: [UInt8], isOpen: Bool)?
    private var unlisted: (entry: Entry, looks: Int)?

    // MARK: Files

    /// What the answer says beyond "ok"; nil for no answer at all.
    mutating func receive(_ message: Message) -> [UInt8]? {
        var reader = ByteReader(message.payload)
        switch message.kind {
        case .createFile:
            guard let size = try? reader.read(UInt32.self), let kind = try? reader.take(2) else { return nil }
            let isTaken = switch Array(kind) {
            case [255, 17]: takesFiles
            case [128, 6]: takesCourses
            case [128, 5]: takesWorkouts
            default: false
            }
            let status: UInt8 = !isTaken ? 3 : size > freeBytes ? 2 : freePlaces == 0 ? 4 : 0
            if status == 0 { incoming = (Int(size), [], false) }
            return [status, 77, 0] + kind + [5, 0]
        case .upload:
            guard let file = incoming, let index = try? reader.read(UInt16.self), index == 77,
                  let size = try? reader.read(UInt32.self), size == file.size else { return [1] + Array(repeating: 0, count: 10) }
            incoming?.isOpen = true
            return [startStatus, 0, 0, 0, 0] + Self.little(file.size) + [0, 0]
        default:
            guard let file = incoming, file.isOpen, let flags = try? reader.read(UInt8.self), flags == 0,
                  let checksum = try? reader.read(UInt16.self), let offset = try? reader.read(UInt32.self) else {
                return [2, 0, 0, 0, 0]
            }
            let start = Int(offset), have = file.bytes.count
            if start == stallsAt { return nil }
            if alwaysComplains { return [1] + Self.little(have) }
            if let status = complaints.removeValue(forKey: start) { return [status] + Self.little(have) }
            guard start == have else { return [4] + Self.little(have) }
            let data = reader.rest()
            guard Checksum.of(data, continuing: Checksum.of(file.bytes)) == checksum else { return [3] + Self.little(have) }
            incoming?.bytes += data
            if have + data.count == file.size { finish() }
            return [0] + Self.little(have + data.count)
        }
    }

    private mutating func finish() {
        guard let bytes = incoming?.bytes else { return }
        incoming = nil
        files.append(bytes)
        guard let app = AppFile(bytes) else { return }  // a file that is no app is taken and never listed
        let id = stride(from: 0, to: 32, by: 2).compactMap { UInt8(app.id.dropFirst($0).prefix(2), radix: 16) }
        unlisted = (Entry(id: id, kind: app.kind == .face ? 3 : 1, name: "New", version: 0, bytes: bytes.count,
                          activity: UInt64(UInt32.max)), looksUntilListed)
    }

    private static func little(_ value: Int) -> [UInt8] {
        var out: [UInt8] = []
        out.append(little: UInt32(value))
        return out
    }

    // MARK: Questions

    /// The answer about an app's options, and the message of its own in which the watch then sends them.
    mutating func answer(aboutOptions question: Fields) -> (answer: Fields?, more: Fields?) {
        guard answers else { return (nil, nil) }
        if let id = question[1]?.data(1) {
            guard installed.contains(where: { $0.id == id }) else {
                return (Fields().with(2, Fields().with(1, data: id).with(2, 2)), nil)
            }
            let entries = (options[id] ?? [:]).map { WatchObject.Entry(.text($0.key), .text($0.value)) }
            let bytes = WatchObject.dictionary(entries + [WatchObject.Entry(.text("count"), .number(3))]).bytes
            return (Fields().with(2, Fields().with(1, data: id).with(2, 1)),
                    Fields().with(5, Fields().with(1, data: id).with(2, data: bytes)))
        }
        guard let told = question[3], let id = told.data(1), let bytes = told.data(2),
              case .dictionary(let entries)? = WatchObject(bytes) else { return (nil, nil) }
        let isThere = installed.contains { $0.id == id }
        if isThere {
            var texts: [String: String] = [:]
            for case (.text(let key), .text(let text)) in entries.map({ ($0.key, $0.value) }) { texts[key] = text }
            options[id] = hears((options[id] ?? [:]).merging(texts) { $1 })
        }
        return (Fields().with(4, Fields().with(1, data: id).with(2, isThere ? 1 : 2)), nil)
    }

    /// The answer to a message for an app: 0 says that it got there.
    mutating func answer(toMessage message: Fields) -> Fields? {
        guard answers, let sent = message[3], let number = sent.text(1), let name = sent.text(2) else { return nil }
        let isThere = installed.contains { entry in
            entry.id.map { String(format: "%02x", $0) }.joined() == name.filter { $0 != "-" }
        }
        if isThere { woken.append(name) }
        return Fields().with(4, Fields().with(1, number).with(2, isThere ? 0 : 1))
    }

    mutating func answer(to question: Fields) -> Fields? {
        guard answers else { return nil }
        if question.has(1) {
            if let (entry, looks) = unlisted {
                unlisted = looks > 1 ? (entry, looks - 1) : nil
                if looks <= 1 {
                    installed.removeAll { $0.id == entry.id }
                    installed.append(entry)
                }
            }
            return Fields().with(2, installed.reduce(Fields().with(1, UInt64(freeBytes)).with(2, UInt64(freePlaces))) {
                var fields = Fields().with(1, data: $1.id).with(2, $1.kind).with(3, $1.name).with(4, 0).with(5, $1.version)
                fields = fields.with(6, "GCK00001").with(7, UInt64($1.bytes))
                if let activity = $1.activity { fields = fields.with(8, activity) }
                return $0.with(3, fields.with(9, 0))
            })
        }
        if let id = question[3]?.data(1) {
            let before = installed.count
            installed.removeAll { $0.id == id }
            return Fields().with(4, Fields().with(1, installed.count < before ? 1 : 2))
        }
        if let id = question[9]?.data(1) {
            guard installed.contains(where: { $0.id == id }) else { return Fields().with(10, Fields().with(1, 2)) }
            let name = id.map { String(format: "%02x", $0) }.joined()
            defer { opened.append(name) }
            return Fields().with(10, Fields().with(1, opened.last == name ? 1 : 0))
        }
        return nil
    }
}
