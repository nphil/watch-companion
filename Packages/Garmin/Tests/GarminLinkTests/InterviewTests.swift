import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

struct InterviewTests {
    private struct Run {
        var events: [WatchEvent]
        /// What the phone said after the introduction.
        var said: [Message]
        var seconds: Double

        var interview: [InterviewEvent] {
            events.compactMap { if case .interview(let event) = $0 { event } else { nil } }
        }
        var answers: [(question: String, bytes: [UInt8])] {
            interview.compactMap { if case .answer(let question, let bytes) = $0 { (question, bytes) } else { nil } }
        }
        /// The structured messages the phone began itself, in order.
        var asked: [Fields] {
            said.filter { $0.kind == .structuredRequest }.compactMap { Fields($0.payload.dropFirst(14)) }
        }
    }

    private func run(_ watch: PretendGarmin = PretendGarmin(), seconds: Double = 600,
                     react: (inout GarminConversation, WatchEvent, Double) -> Void = { _, _, _ in }) -> Run {
        var wire = Wire(), watch = watch
        var phone = GarminConversation(phone: .test)
        phone.open(packetSize: 147, now: 0)
        _ = wire.run(&phone, &watch, seconds: 60)
        let (before, start) = (watch.heard.count, wire.now)
        var last = start
        phone.interview(now: start)
        let events = wire.run(&phone, &watch, seconds: seconds) { phone, event, now in
            last = now
            react(&phone, event, now)
        }
        #expect(phone.deadline == nil, "nothing left to wait for")
        return Run(events: events, said: Array(watch.heard.dropFirst(before)), seconds: last - start)
    }

    /// Apps, pages and values only: nothing that could change the watch.
    private func expectReadOnly(_ said: [Message]) {
        for message in said {
            switch message.kind {
            case .answer: continue
            case .structuredRequest:
                guard let fields = Fields(message.payload.dropFirst(14)), fields.all.count == 1,
                      let service = fields.all.first?.number, let inner = fields[service] else {
                    Issue.record("unreadable question")
                    continue
                }
                let allowed = [3: [1], 42: [1, 3]][service] ?? []
                #expect(inner.all.count == 1 && allowed.contains(inner.all.first?.number ?? 0), "service \(service)")
            case .download, .fileFlags, .systemEvent:
                // A file sync in between: reading a file and saying that it is done. Nothing is marked.
                #expect(message.kind != .fileFlags)
            default:
                Issue.record("sent \(message.kind)")
            }
        }
    }

    @Test func asksForTheAppsAndEveryPageOnce() throws {
        let run = run()
        let questions = run.answers.map(\.question)
        #expect(questions.prefix(2) == ["apps", "page none"])
        #expect(Set(questions).count == questions.count, "nothing is asked twice")
        for page in [16, 201, 202, 303] {
            #expect(questions.contains("page \(page)") && questions.contains("values \(page)"), "page \(page)")
        }
        let silent = try #require(run.answers.first { $0.question == "page \(PretendGarmin.silentPage)" })
        #expect(silent.bytes.isEmpty)
        #expect(!questions.contains("values \(PretendGarmin.silentPage)"))
        #expect(run.interview.last == .finished && run.interview.count { $0 == .finished } == 1)
        #expect(run.asked.count == questions.count)
        let apps = try #require(run.answers.first.flatMap { Fields($0.bytes[...]) }?[3]?[2])
        #expect(apps.all.count { $0.number == 3 } == 12, "a long answer arrives whole")
        expectReadOnly(run.said)
    }

    @Test func followsTheLinksBreadthFirstBeforeFurtherGuesses() {
        let questions = run().answers.map(\.question)
        func at(_ question: String) -> Int { questions.firstIndex(of: question) ?? .max }
        #expect(at("page 201") < at("page 303") && at("page 202") < at("page 303"))
        #expect(at("page 404") < at("page 32"), "what a page names comes before the next guess")
    }

    @Test func givesWayToASync() {
        var watch = PretendGarmin()
        watch.files = [.init(index: 1, kind: .monitoring, stamp: 1, bytes: [UInt8](repeating: 7, count: 20_000))]
        var isStarted = false
        let run = run(watch) { phone, event, now in
            if case .interview(.answer("page none", _)) = event, !isStarted {
                isStarted = true
                phone.startSync(marksSynced: false, wish: { _ in .fetch }, now: now)
            }
            if case .sync(.received) = event { phone.stored(true, now: now) }
        }
        let kinds = run.said.map(\.kind)
        let first = kinds.firstIndex(of: .download) ?? .max, last = kinds.firstIndex(of: .systemEvent) ?? 0
        #expect(first < last)
        #expect(!kinds[first...last].contains(.structuredRequest), "no question while files travel")
        #expect(kinds[last...].contains(.structuredRequest), "and on it goes afterwards")
        #expect(run.events.contains(.sync(.finished)))
        #expect(run.interview.last == .finished)
        #expect(run.answers.map(\.question).contains("page 303"))
        expectReadOnly(run.said)
    }

    @Test func stopsAtTheLimit() {
        var watch = PretendGarmin()
        watch.isEndless = true
        let run = run(watch)
        #expect(run.asked.count == Interview.limit)
        #expect(run.interview.last == .finished)
        expectReadOnly(run.said)
    }

    @Test func stopsWhenTheWaitingAddsUp() {
        // A watch whose every page names two more that it never answers.
        var watch = PretendGarmin()
        watch.pages = [:]
        watch.pages[16] = (1000..<1100).map { $0 }
        watch.isSilentBeyond = 999
        let run = run(watch, seconds: 2000)
        #expect(run.interview.last == .finished)
        #expect(run.seconds > Interview.budget - Interview.patience && run.seconds < Interview.budget + 2 * Interview.patience)
    }

    @Test func saysWhenItIsCutOff() {
        var wire = Wire(), watch = PretendGarmin()
        var keeper = LinkKeeper.test()
        let isAsked = keeper.interview(now: 0)
        #expect(!isAsked, "no watch, no interview")
        var phone = GarminConversation(phone: .test)
        phone.interview(now: 0)
        #expect(!phone.isInterviewing, "not before the introduction")
        phone.open(packetSize: 147, now: 0)
        _ = wire.run(&phone, &watch, seconds: 60)
        phone.interview(now: wire.now)
        var isClosed = false
        let events = wire.run(&phone, &watch, seconds: 100) { _, event, _ in
            if case .interview(.answer) = event { isClosed = true }
        }
        #expect(isClosed)
        watch.closeConversation()
        let after = wire.run(&phone, &watch, seconds: 10)
        #expect(events.contains(.interview(.finished)) && !after.contains(.interview(.failed)), "it was over already")

        phone.open(packetSize: 147, now: 1000)
        var second = Wire(), fresh = PretendGarmin()
        _ = second.run(&phone, &fresh, seconds: 1100)
        phone.interview(now: second.now)
        _ = phone.nextPacket(now: second.now)
        fresh.closeConversation()
        let cut = second.run(&phone, &fresh, seconds: 100)
        #expect(cut.count { $0 == .interview(.failed) } == 1)
        #expect(!phone.isInterviewing && phone.deadline == nil)
    }

    @Test func keepsItsQuestionsOutOfTheTrace() {
        var options = LinkOptions()
        options.isTracing = true
        var wire = Wire(), watch = PretendGarmin()
        var phone = GarminConversation(phone: .test, options: options)
        phone.open(packetSize: 147, now: 0)
        _ = wire.run(&phone, &watch, seconds: 60)
        phone.interview(now: wire.now)
        let lines = wire.run(&phone, &watch, seconds: 600).filter { if case .trace = $0 { true } else { false } }
        #expect(lines.isEmpty)
    }
}
