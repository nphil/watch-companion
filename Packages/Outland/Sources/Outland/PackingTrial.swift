import WatchLink

/// Whether the watch can read packed answers, and packed in which way: nobody has written that down. So it is tried on an
/// answer that does not matter, that of a `note`, and Outland's next note says what became of it: `unpacked+N`, or
/// `error+CODE`, or `ended+early+N` when it had no proper end. What comes out is for the journal; pieces of maps are never
/// packed.
struct PackingTrial: Codable, Equatable {
    /// What is still to be tried, in this order.
    private var left = Packing.allCases
    /// Nothing was heard yet about the last one that was tried.
    private(set) var isOpen = false

    /// The next one to try, nil when there is nothing (more) to find out. One without any word was the last: perhaps the
    /// watch could not cope with it at all.
    mutating func begin() -> Packing? {
        if isOpen { left = [] }
        isOpen = !left.isEmpty
        return left.first
    }

    /// The third byte of the answer, which Outland repeats.
    static func number(of way: Packing) -> UInt8 {
        UInt8(Packing.allCases.firstIndex(of: way)! + 1)
    }

    /// Takes in what Outland says. What comes back is for the journal; nil when this was about something else.
    mutating func hear(_ note: String) -> String? {
        let words = note.split(separator: "+").map(String.init)
        guard words.count >= 2 else { return nil }
        if words[0] == "unpacked", let way = Packing.allCases.first(where: { String(Self.number(of: $0)) == words[1] }) {
            (left, isOpen) = ([], false)
            return "The watch reads packed answers (\(way.rawValue))"
        }
        if words[0] == "ended", isOpen {
            (left, isOpen) = ([], false)
            return "Outland ended early after the packed answer: not tried again"
        }
        guard words[0] == "error", isOpen, let tried = left.first else { return nil }
        isOpen = false
        // The answer did not get there: the phone was away, the request was taken back or the watch had too many open.
        if ["-104", "-5", "-101"].contains(words[1]) { return nil }
        left.removeFirst()
        return "The watch does not read packed answers (\(tried.rawValue)): \(words[1])"
    }
}
