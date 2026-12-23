import Foundation

/// A read-only interview of the watch: its installed apps, then its settings pages with their current values.
///
/// It only asks: for the apps (service 3, field 1), for a page (service 42, field 1) and for a page's values (42,
/// field 3). The requests that change anything (42 field 5, the other ones of service 3) are not written here at all.
///
/// What a page's rows look like is not known, so every number in a page may be the number of a further page: each is
/// asked once, breadth first. Where a number led to a page, the numbers found at the same place go first.
struct Interview: Sendable {
    /// Seconds an answer may take, or the next piece of a long one.
    static let patience = 6.0
    /// Questions, and seconds spent waiting for answers, after which it ends.
    static let limit = 150
    static let budget = 180.0

    /// Where the watch's first settings page may be; no recording shows it. No number at all comes first.
    private static let firstPages: [UInt64?] = [nil, 0, 1, 2, 3, 4, 5, 8, 10, 16, 32, 100, 256, 1000, 4096, 32768]

    struct Question: Sendable {
        enum Kind: Sendable { case apps, page, values }

        var kind: Kind
        var number: UInt64?
        /// The fields, outermost first, under which a page had this number.
        var path: [Int] = []

        var name: String {
            kind == .apps ? "apps" : "\(kind == .page ? "page" : "values") \(number.map(String.init) ?? "none")"
        }
    }

    private struct Open: Sendable {
        let id: UInt16
        let question: Question
        let since: Double
        var deadline: Double
    }

    private let language: String
    private var open: Open?
    /// Asked before anything else: the apps at the start, then the values of the page just read.
    private var follow: Question? = Question(kind: .apps)
    private var found: [Question] = []
    private var guesses = Interview.firstPages
    /// Page numbers that were asked or are waiting to be.
    private var seen: Set<UInt64> = []
    /// The paths under which a number turned out to be a page.
    private var links: Set<[Int]> = []
    private var spent = 0.0
    private(set) var asked = 0
    private(set) var done = 0

    init(language: String) {
        self.language = language
    }

    /// The number of the open question's message, and until when it is waited for.
    var openID: UInt16? { open?.id }
    var deadline: Double? { open?.deadline }
    /// Questions asked and known to come.
    var total: Int { min(Self.limit, asked + (follow == nil ? 0 : 1) + found.count + guesses.count) }

    /// Takes the next question off the list; nil when there is none or the time is used up.
    mutating func take() -> Question? {
        guard asked < Self.limit, spent < Self.budget else { return nil }
        if let question = follow {
            follow = nil
            return question
        }
        if !found.isEmpty { return found.remove(at: found.firstIndex { links.contains($0.path) } ?? 0) }
        while !guesses.isEmpty {
            let number = guesses.removeFirst()
            if number.map({ seen.insert($0).inserted }) ?? true { return Question(kind: .page, number: number) }
        }
        return nil
    }

    func message(for question: Question) -> Fields {
        var about = Fields()
        if let number = question.number { about = about.with(1, number) }
        switch question.kind {
        case .apps: return Fields().with(3, Fields().with(1, Fields().with(1, 5)))  // every kind
        case .page: return Fields().with(42, Fields().with(1, about.with(2, 1).with(3, language)))  // one level deep
        case .values: return Fields().with(42, Fields().with(3, about))
        }
    }

    mutating func sent(_ question: Question, as id: UInt16, now: Double) {
        asked += 1
        open = Open(id: id, question: question, since: now, deadline: now + Self.patience)
    }

    /// A piece of a long answer arrived.
    mutating func wait(now: Double) {
        open?.deadline = now + Self.patience
    }

    /// Closes the open question; empty `answer`: none came. Returns the question's name.
    mutating func close(_ answer: [UInt8], now: Double) -> String? {
        guard let open else { return nil }
        self.open = nil
        spent += now - open.since
        done += 1
        if open.question.kind == .page { read(answer, to: open.question) }
        return open.question.name
    }

    /// A page with rows has nested fields; "no such page" has numbers only or nothing.
    private mutating func read(_ answer: [UInt8], to question: Question) {
        guard let page = Fields(answer[...])?[42]?[2], page.all.contains(where: {
            if case .bytes(let bytes) = $0.value { !bytes.isEmpty } else { false }
        }) else { return }
        if !question.path.isEmpty { links.insert(question.path) }
        follow = Question(kind: .values, number: question.number)
        var numbers: [(number: UInt64, path: [Int])] = []
        Self.collect(page, under: [], into: &numbers)
        // What a tap does sits deeper in a row than the row's own numbers.
        for (number, path) in numbers.sorted(by: { $0.path.count > $1.path.count }) where seen.insert(number).inserted {
            found.append(Question(kind: .page, number: number, path: path))
        }
    }

    private static func collect(_ fields: Fields, under path: [Int], into out: inout [(number: UInt64, path: [Int])]) {
        for (field, value) in fields.all {
            switch value {
            case .number(let number):
                if number <= UInt32.max { out.append((number, path + [field])) }
            case .bytes(let bytes):
                if path.count < 8, !isText(bytes), let inner = Fields(bytes) {
                    collect(inner, under: path + [field], into: &out)
                }
            }
        }
    }

    /// Titles must not be read as fields. Short ones may be either, and are read.
    private static func isText(_ bytes: ArraySlice<UInt8>) -> Bool {
        bytes.count > 4 && String(bytes: bytes, encoding: .utf8)?.unicodeScalars.allSatisfy { $0.value >= 0x20 } == true
    }
}
