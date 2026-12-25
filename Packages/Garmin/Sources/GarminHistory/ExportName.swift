import Foundation

/// A name the person sees on the maker's page, out of the export's summaries of activities:
/// `[{"summarizedActivitiesExport":[{"name":…,"startTimeGmt":ms,"activityType":"…"}]}]`.
struct ExportName: Equatable {
    var name: String
    /// UTC seconds.
    var start: Int

    static func areIn(_ start: [UInt8]) -> Bool {
        guard start.first == UInt8(ascii: "[") || start.first == UInt8(ascii: "{") else { return false }
        return String(decoding: start, as: UTF8.self).contains("summarizedActivitiesExport")
    }

    /// Nothing for what is not such a file. A name that only says the kind, like "Running", is the maker's, not a
    /// person's.
    static func read(_ bytes: [UInt8]) -> [ExportName] {
        guard let json = try? JSONSerialization.jsonObject(with: Data(bytes)) else { return [] }
        let groups = (json as? [Any]) ?? [json]
        return groups.flatMap { group -> [ExportName] in
            let activities = (group as? [String: Any])?["summarizedActivitiesExport"] as? [Any] ?? []
            return activities.compactMap(name)
        }
    }

    private static func name(_ activity: Any) -> ExportName? {
        guard let activity = activity as? [String: Any],
              let name = (activity["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
              let milliseconds = (activity["startTimeGmt"] ?? activity["beginTimestamp"]) as? Double,
              milliseconds > 0, milliseconds < 1e14
        else { return nil }
        let type = activity["activityType"]
        let kinds = [type as? String, (type as? [String: Any])?["typeKey"] as? String, activity["sportType"] as? String]
        let plain = bare(name)
        guard !kinds.contains(where: { $0.map(bare) == plain }) else { return nil }
        return ExportName(name: name, start: Int((milliseconds / 1000).rounded()))
    }

    private static func bare(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
