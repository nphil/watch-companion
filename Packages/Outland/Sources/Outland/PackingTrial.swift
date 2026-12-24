import WatchLink

/// Whether the watch can read packed answers, and packed in which way: nobody has written that down. So it is tried on an
/// answer that does not matter, that of a `note`, and Outland's next note says what became of it: `unpacked+N`, or
/// `error+CODE`. Pieces of maps are packed only after that has worked, and never again once one could not be read.
struct PackingTrial: Codable, Equatable {
    /// What has not failed, in the order to try.
    private var left = Packing.allCases
    private var works = false
    /// How often the first of them was tried without word of the outcome: the app on the watch may have been closed.
    private var open = 0

    /// How to pack, once it is known.
    var way: Packing? { works ? left.first : nil }

    /// The next one to try, nil when there is nothing (more) to find out.
    mutating func begin() -> Packing? {
        if works { return nil }
        if open == 3 {
            left.removeFirst()
            open = 0
        }
        if !left.isEmpty { open += 1 }
        return left.first
    }

    /// Takes in what Outland says. What comes back is for the journal; nil when this was about something else.
    mutating func hear(_ note: String) -> String? {
        let words = note.split(separator: "+").map(String.init)
        guard let tried = left.first, words.count >= 2, works || open > 0 else { return nil }
        if words[0] == "unpacked", !works {
            (works, open) = (true, 0)
            return "The watch reads packed answers (\(tried.rawValue))"
        }
        // Not when the phone was away, the request was taken back or the watch had too many open.
        guard words[0] == "error", !["-104", "-5", "-101"].contains(words[1]) else { return nil }
        if works {
            guard ["-400", "-402", "-403"].contains(words[1]) else { return nil }
            (works, left) = (false, [])
            return "No more packed answers (\(tried.rawValue)): the watch says \(words[1])"
        }
        left.removeFirst()
        open = 0
        return "The watch does not read packed answers (\(tried.rawValue)): \(words[1])"
    }
}
