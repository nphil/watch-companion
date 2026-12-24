import WatchLink

/// The questions about the watch's settings, asked one at a time. It does no sending itself: the conversation takes
/// `next`, says under which number it sent it, and hands back what answers that number.
///
/// A question is made only here (`message`), so here is where pages that must not be asked for are refused.
struct SettingsExchange: Sendable {
    /// Seconds an answer may take, or the next piece of a long one.
    static let patience = 6.0
    /// A link lost this soon after a page question went unanswered may still be its doing.
    static let aftermath = 10.0

    enum Job: Equatable, Sendable {
        /// The page itself; its values follow at once.
        case page(SettingsAddress, isHome: Bool)
        /// The values of a page we have. `isNew`: the second half of asking for a page.
        case values(Int, isNew: Bool)
        case change(page: Int, row: Int, SettingsChange)

        /// The page a question is about, when it reads one.
        var readPage: Int? {
            switch self {
            case .page(let address, _): address.page
            case .values(let page, _): page
            case .change: nil
            }
        }
    }

    private struct Loaded: Sendable {
        var definition: Fields
        var values: [Int: Fields] = [:]
        let address: SettingsAddress
        let isHome: Bool
        /// Moves and removals the watch took that the definition at hand does not show yet.
        var taken: [(row: Int, change: SettingsChange)] = []
    }

    private let locale: String
    private var queue: [Job] = []
    private var open: (id: UInt16, job: Job, deadline: Double)?
    private var pages: [Int: Loaded] = [:]
    private var unanswered: (page: Int, until: Double)?
    private var events: [SettingsEvent] = []

    init(locale: String) {
        self.locale = locale
    }

    var isDue: Bool { open == nil && !queue.isEmpty }
    var deadline: Double? { open?.deadline }

    mutating func takeEvents() -> [SettingsEvent] {
        defer { events.removeAll() }
        return events
    }

    /// The page whose question is open, or went unanswered just before.
    func pageAtRisk(now: Double) -> Int? {
        open?.job.readPage ?? unanswered.flatMap { now <= $0.until ? $0.page : nil }
    }

    // MARK: What the app asks

    mutating func ask(_ page: SettingsAddress?) {
        let address = page ?? SettingsAddress(page: SettingsPages.home)
        let job = Job.page(address, isHome: page == nil)
        guard !SettingsPages.isForbidden(address.page) else { return events.append(.unavailable(page)) }
        if !queue.contains(job), open?.job != job { queue.append(job) }
    }

    mutating func refresh(_ page: Int) {
        let job = Job.values(page, isNew: false)
        if pages[page] != nil, !queue.contains(job), open?.job != job { queue.append(job) }
    }

    mutating func change(page: Int, row: Int, to change: SettingsChange) {
        queue.append(.change(page: page, row: row, change))
    }

    // MARK: Asking

    /// The next question, when none is open. Call `sent` with the number it went out under.
    mutating func next() -> (job: Job, message: Fields)? {
        while open == nil, !queue.isEmpty {
            let job = queue.removeFirst()
            if let message = message(for: job) { return (job, message) }
            fail(job)  // it cannot be asked
        }
        return nil
    }

    mutating func sent(_ job: Job, as id: UInt16, now: Double) {
        open = (id, job, now + Self.patience)
    }

    /// A piece of the open question's answer arrived.
    mutating func wait(for id: UInt16, now: Double) {
        if open?.id == id { open?.deadline = now + Self.patience }
    }

    /// The watch did not take the question.
    mutating func refused(_ id: UInt16) {
        guard let job = open?.job, open?.id == id else { return }
        open = nil
        fail(job)
    }

    mutating func expire(now: Double) {
        guard let question = open, question.deadline <= now else { return }
        open = nil
        if let page = question.job.readPage { unanswered = (page, now + Self.aftermath) }
        fail(question.job)
    }

    /// Nil: no question may be made for this job.
    private func message(for job: Job) -> Fields? {
        switch job {
        case .page(let address, _):
            guard !SettingsPages.isForbidden(address.page) else { return nil }
            // Depth 0: the page alone. The watch builds no linked page, which may be one that crashes it.
            let ask = Fields().with(1, UInt64(address.page)).with(2, 0).with(3, locale)
            return Fields().with(42, Fields().with(1, ask))
        case .values(let page, _):
            guard !SettingsPages.isForbidden(page), let loaded = pages[page] else { return nil }
            var ask = Fields().with(1, UInt64(page)).with(2, locale)
            if let token = loaded.address.token { ask = ask.with(3, data: token) }
            return Fields().with(42, Fields().with(3, ask))
        case .change(let page, let item, .menu):
            guard !SettingsPages.isForbidden(page), let loaded = pages[page] else { return nil }
            return SettingsPages.press(item, of: loaded.definition).map { Fields().with(42, $0) }
        case .change(let page, let row, let change):
            guard !SettingsPages.isForbidden(page), let loaded = pages[page],
                  let shown = SettingsPages.page(loaded.definition, values: loaded.values).row(row),
                  !shown.isDisabled else { return nil }
            // A change of a list names the item, not the row that holds the list.
            var ask = Fields().with(1, UInt64(page)).with(2, UInt64(truncatingIfNeeded: change.item ?? row))
            if let token = loaded.address.token { ask = ask.with(10, data: token) }
            return SettingsPages.change(change, of: shown, to: ask).map { Fields().with(42, Fields().with(5, $0)) }
        }
    }

    // MARK: Answers

    /// `settings` is field 42 of the watch's reply. False when it answers no open question.
    mutating func answered(_ id: UInt16, _ settings: Fields, bytes: [UInt8]) -> Bool {
        guard let job = open?.job, open?.id == id else { return false }
        open = nil
        switch job {
        case .page(let address, let isHome):
            let reply = settings[2]
            let found = reply?.list(2) ?? []
            let definition = found.first { $0.integer(1) == address.page } ?? found.first
            guard let reply, reply.number(1) != 2, let definition else {
                fail(job)
                return true
            }
            pages[address.page] = Loaded(definition: definition, address: address, isHome: isHome)
            events.append(.answer(page: address.page, isValues: false, bytes: bytes))
            queue.insert(.values(address.page, isNew: true), at: 0)
        case .values(let page, _):
            guard let reply = settings[4], reply.number(1) ?? 0 == 0 else {
                fail(job)
                return true
            }
            merge(reply[2], into: page)
            events.append(.answer(page: page, isValues: true, bytes: bytes))
            if let loaded = pages[page] { events.append(.page(shown(loaded, page), isHome: loaded.isHome)) }
        case .change(let page, _, .menu):
            guard let reply = settings[11] else {
                fail(job)
                return true
            }
            pressed(reply, on: page)
        case .change(let page, let row, let change):
            guard let reply = settings[6] else {
                fail(job)
                return true
            }
            changed(reply, page: page, row: row, change)
        }
        return true
    }

    /// The answer to a change: 1 status, 2 message, 3 values, 4 read again, 5 leave.
    private mutating func changed(_ reply: Fields, page: Int, row: Int, _ change: SettingsChange) {
        merge(reply[3], into: page)
        // The order of a list is in the page, not in its values: it is read again after every answer.
        let isOfList = change.item != nil
        if isOfList {
            if reply.number(1) ?? 0 == 0 { pages[page]?.taken.append((row, change)) } else { dropMoves(of: page) }
        }
        guard let loaded = pages[page] else { return }
        events.append(.changed(shown(loaded, page), isHome: loaded.isHome,
                               message: SettingsPages.message(reply[2]), leaves: reply.number(5) == 1))
        if isOfList || reply.number(4) == 1 { readAgain(loaded) }
    }

    /// The answer to a menu item: 1 status, 2 message, 3 read again, 4 leave.
    private mutating func pressed(_ reply: Fields, on page: Int) {
        guard let loaded = pages[page] else { return }
        let leaves = reply.number(4) == 1
        events.append(.changed(shown(loaded, page), isHome: loaded.isHome,
                               message: SettingsPages.message(reply[2]), leaves: leaves))
        if leaves {
            // What the page was about is gone: the list that led to it is read again.
            pages[page] = nil
            for above in pages.values where above.definition.list(5).contains(where: { $0[9]?.integer(2) == page }) {
                readAgain(above)
            }
        } else if reply.number(3) == 1 {
            readAgain(loaded)
        }
    }

    /// Next, before whatever else waits.
    private mutating func readAgain(_ loaded: Loaded) {
        let job = Job.page(loaded.address, isHome: loaded.isHome)
        queue.removeAll { $0 == job }
        queue.insert(job, at: 0)
    }

    /// After a move the watch did not take, those that waited would put other things in other places.
    private mutating func dropMoves(of page: Int) {
        queue.removeAll { job in
            if case .change(page, _, let change) = job { change.item != nil } else { false }
        }
    }

    private mutating func merge(_ values: Fields?, into page: Int) {
        for row in values?.list(4) ?? [] { pages[page]?.values[row.integer(1) ?? 0] = row }
    }

    /// The page as it stands, with the changes still waiting to be sent already made.
    private func shown(_ loaded: Loaded, _ number: Int) -> SettingsPage {
        var page = SettingsPages.page(loaded.definition, values: loaded.values)
        for (row, change) in loaded.taken { page = page.applying(change, to: row) }
        for case .change(number, let row, let change) in queue { page = page.applying(change, to: row) }
        return page
    }

    private mutating func fail(_ job: Job) {
        switch job {
        case .page(let address, let isHome):
            events.append(.unavailable(isHome ? nil : address))
        case .values(let page, let isNew):
            if isNew, let loaded = pages.removeValue(forKey: page) {
                events.append(.unavailable(loaded.isHome ? nil : loaded.address))
            }
        case .change(let page, _, let change):
            if change.item != nil { dropMoves(of: page) }
            if let loaded = pages[page] {
                events.append(.changed(shown(loaded, page), isHome: loaded.isHome, message: nil, leaves: false))
                if change.item != nil { readAgain(loaded) }
            } else {
                events.append(.unavailable(SettingsAddress(page: page)))
            }
        }
    }
}
