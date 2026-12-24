import Foundation

/// A report's files as attachments.
public enum FileGroups {
    /// Puts neighbouring files together, at most `limit` bytes a group: one attachment each. A file larger than that
    /// is a group of its own.
    public static func of(_ sizes: [Int], limit: Int) -> [Range<Int>] {
        var groups: [Range<Int>] = []
        var start = 0, size = 0
        for (index, next) in sizes.enumerated() {
            if index > start, size + next > limit {
                groups.append(start..<index)
                (start, size) = (index, 0)
            }
            size += next
        }
        if start < sizes.count { groups.append(start..<sizes.count) }
        return groups
    }
}

public enum PhoneKind {
    /// The name an iPhone is sold under, or its identifier for one not listed.
    public static func name(_ machine: String) -> String {
        names[machine] ?? machine
    }

    private static let names = [
        "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max",
        "iPhone12,8": "iPhone SE 2", "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max", "iPhone14,2": "iPhone 13 Pro",
        "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
        "iPhone14,6": "iPhone SE 3", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15",
        "iPhone15,5": "iPhone 15 Plus", "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16",
        "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e", "iPhone18,1": "iPhone 17 Pro",
        "iPhone18,2": "iPhone 17 Pro Max", "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air",
        "iPhone18,5": "iPhone 17e",
    ]
}
