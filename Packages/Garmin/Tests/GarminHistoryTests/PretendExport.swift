import Foundation
@testable import GarminFiles
import PretendZip

/// Made-up recordings and exports of a made-up person.
enum PretendExport {
    /// 2025-06-01 10:00:00 UTC.
    static let morning = 1_748_772_000
    /// FIT counts from the end of 1989.
    static let fitEpoch = 631_065_600

    static func fit(kind: Int, created: Int, serial: Int = 123,
                    _ content: (inout FitBuilder) -> Void = { _ in }) -> [UInt8] {
        var builder = FitBuilder()
        builder.message(0, [.enumeration(0, kind), .uint16(1, 1), .uint16(2, 4585), .uint32z(3, serial),
                            .uint32(4, created - fitEpoch), .uint16(5, 1)])
        content(&builder)
        return builder.file()
    }

    /// An hour's run.
    static func run(_ start: Int, serial: Int = 123) -> [UInt8] {
        fit(kind: 4, created: start + 3600, serial: serial) {
            $0.message(18, [.uint32(253, start + 3600 - fitEpoch), .uint32(2, start - fitEpoch), .enumeration(5, 1),
                            .uint32(7, 3_600_000), .uint32(9, 1_000_000)])
        }
    }

    /// Steps counted through an hour.
    static func day(_ start: Int, steps: Int, serial: Int = 123) -> [UInt8] {
        fit(kind: 32, created: start, serial: serial) {
            for minute in 1...3 {
                $0.message(55, [.uint32(253, start + minute * 600 - fitEpoch), .enumeration(5, 6),
                                .uint32(3, steps * minute / 3), .uint16(19, 10 * minute)])
            }
        }
    }

    /// Says nothing about the wearer.
    static func settings() -> [UInt8] { fit(kind: 2, created: morning) }

    /// Points and a lap, like an activity, but a plan.
    static func course() -> [UInt8] {
        fit(kind: 6, created: morning) {
            $0.message(20, [.uint32(253, morning - fitEpoch), .degrees(0, 38.57), .degrees(1, -78.29)])
        }
    }

    static func names(_ activities: [(start: Int, name: String, type: String)]) -> [UInt8] {
        let entries = activities.map {
            #"{"activityId":1,"name":"\#($0.name)","activityType":"\#($0.type)","startTimeGmt":\#($0.start * 1000).0}"#
        }
        return Array(#"[{"summarizedActivitiesExport":[\#(entries.joined(separator: ","))]}]"#.utf8)
    }

    /// Laid out like an account's export: recordings in ZIPs inside the ZIP, summaries next to them.
    static func export(_ parts: [[PretendZip.File]], names: [UInt8]? = nil, isZip64: Bool = false) -> [UInt8] {
        var files = parts.enumerated().map {
            PretendZip.File("id/DI_CONNECT/DI-Connect-Uploaded-Files/Part\($0.offset).zip",
                            PretendZip.archive($0.element, isZip64: isZip64), isDeflated: $0.offset % 2 == 1)
        }
        if let names { files.append(.init("id/DI_CONNECT/DI-Connect-Fitness/a_0_summarizedActivities.json", names)) }
        files.append(.init("id/DI_CONNECT/DI-Connect-User/user_profile.json", Array("{}".utf8)))
        files.append(.init("id/readme.txt", Array("hello".utf8), isDeflated: false))
        return PretendZip.archive(files, isZip64: isZip64)
    }

    static func write(_ bytes: [UInt8], into folder: URL, _ name: String = "export.zip") throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try Data(bytes).write(to: url)
        return url
    }
}
