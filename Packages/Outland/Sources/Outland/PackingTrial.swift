import WatchLink

/// Whether the watch can read packed answers, and packed in which way: nobody has written that down. So it is tried on an
/// answer that does not matter, that of a `note`, and Outland's next note says what became of it: `unpacked+N`, or
/// `error+CODE`, or `ended+early+N` when it had no proper end, which ends the trial for good. What comes out is for the
/// journal; pieces of maps are never packed.
struct PackingTrial: Codable, Equatable {
    /// What is still to be tried, in this order.
    private var left = Packing.allCases
    /// Nothing was heard yet about the last one that was tried.
    private(set) var isOpen = false
    /// How often nothing was heard about it at all.
    private var silences = 0

    /// The next one to try, nil when there is nothing (more) to find out. No word about the last one means that Outland was
    /// closed at that moment, for of a crash it tells; or that the watch dropped the answer. So it gets a second chance.
    mutating func begin() -> Packing? {
        if isOpen {
            silences += 1
            if silences == 2 { giveUp() }
        }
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
        // -1, -2: no answer came in time, which is no word about this one.
        guard words[0] == "error", isOpen, let tried = left.first, !["-1", "-2"].contains(words[1]) else { return nil }
        // The answer did not get there: the phone was away, the request was taken back or the watch had too many open.
        if ["-104", "-5", "-101"].contains(words[1]) {
            silences = -1  // the next silence is none
            return nil
        }
        isOpen = false
        giveUp()
        return "The watch does not read packed answers (\(tried.rawValue)): \(words[1])"
    }

    private mutating func giveUp() {
        left.removeFirst()
        silences = 0
    }
}
