import Diagnostics
import Foundation
import MetricKit

/// What iOS tells about a crash or a standstill of the app, as soon as it runs again. The journal gets one line with the
/// cause and the way there, in names of binaries and offsets; the whole of it is kept for the report. The offsets of our
/// own binary are read with the symbols that `testflight.yml` keeps of each build.
@MainActor
enum CrashNotes {
    private static let manager = MetricManager()
    private static let folder = URL.applicationSupportDirectory.appending(path: "crashes", directoryHint: .isDirectory)
    private static let mostKept = 6
    private static let mostFrames = 24

    /// Listens for as long as the app runs.
    static func follow() {
        Task {
            for await report in manager.diagnosticReports {
                guard let words = words(for: report.result) else { continue }
                LinkModel.shared.journal.note("\(words.what), build \(report.environment.applicationBuildVersion): \(words.why) at "
                    + way(through: words.tree), .problem)
                keep(report)
            }
        }
    }

    /// The kept ones, newest last.
    static var files: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func words(for result: DiagnosticResult) -> (what: String, why: String, tree: CallStackTree)? {
        switch result {
        case .crash(let crash):
            // Of what an exception says only the form: what was filled in can be anybody's.
            let why: [String?] = [
                crash.terminationCategory?.rawValue, crash.exceptionType.map { "exception \($0)" }, crash.signal.map { "signal \($0)" },
                crash.exceptionCode.map { "code \($0)" }, crash.exceptionReason.map { "\($0.exceptionName) \($0.formatString)" },
                crash.terminationReason?.rawValue,
            ]
            return ("Crash", why.compactMap(\.self).joined(separator: ", "), crash.callStackTree)
        case .hang(let hang):
            return ("Standstill", String(format: "%.1f s", hang.hangDuration.converted(to: .seconds).value), hang.callStackTree)
        case .memoryException(let memory):
            return ("Out of memory", "over the limit", memory.callStackTree)
        case .cpuException(let load):
            return ("Too busy", String(format: "%.0f s", load.totalCPUTime.converted(to: .seconds).value), load.callStackTree)
        default:
            return nil
        }
    }

    /// The thread it happened on, from the first frame iOS names: `App+18244 < SwiftUICore+99120 < …`.
    private static func way(through tree: CallStackTree) -> String {
        let thread = tree.callStackThreads.first { $0.threadAttributed == true } ?? tree.callStackThreads.first
        var names: [String] = [], next = thread?.rootFrames.first
        while let frame = next, names.count < mostFrames {
            names.append("\(frame.binaryName(from: tree) ?? "?")+\(frame.offsetIntoBinaryTextSegment ?? 0)")
            next = frame.subFrames.first
        }
        return names.joined(separator: " < ")
    }

    private static func keep(_ report: DiagnosticReport) {
        guard let data = try? JSONEncoder().encode(report) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "crash-\(Int(report.timeRange.end.timeIntervalSince1970)).json"
        try? data.write(to: folder.appending(path: name), options: .atomic)
        for old in files.dropLast(mostKept) { try? FileManager.default.removeItem(at: old) }
    }
}
