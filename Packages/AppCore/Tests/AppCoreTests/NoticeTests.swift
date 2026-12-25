import Foundation
import Testing
@testable import AppCore

struct NoticeSorterTests {
    private func notice(_ app: String = "org.example.app", _ title: String, _ text: String, sender: String? = nil) -> PhoneNotice {
        PhoneNotice(app: app, title: title, text: text, sender: sender, time: .now)
    }

    @Test(arguments: [
        "Your verification code is 482913", "Use code 4829 to sign in", "123-456 is your one-time passcode", "G-482913 is your verification code",
        "OTP: 90817263. Do not share it.",
    ])
    func knowsACode(text: String) {
        #expect(NoticeSorter.known(notice("org.example.app", "Bank", text)) == .code)
    }

    @Test(arguments: [
        "Use code SAVE20 for 20% off", "Verify your order of $1234.56", "The code review is at 14:30", "Meet me at 1234 Main St",
        "Your parcel 1Z999 arrives today", "PIN pad battery at 45%",
    ])
    func doesNotSeeCodesEverywhere(text: String) {
        #expect(NoticeSorter.known(notice("org.example.app", "Shop", text)) != .code)
    }

    @Test func knowsWhoWroteAndWhatAnAppAlwaysSends() {
        #expect(NoticeSorter.known(notice("net.whatsapp.WhatsApp", "Anna", "Hi", sender: "Anna")) == .message)
        #expect(NoticeSorter.known(notice("net.whatsapp.WhatsApp", "WhatsApp", "Backup finished")) == nil, "the model decides")
        #expect(NoticeSorter.known(notice("com.apple.reminders", "Bins", "Today")) == .plan)
        #expect(NoticeSorter.known(notice("com.google.Gmail", "Shop", "50% off")) == nil)
        #expect(NoticeSorter.guess(notice("com.burbn.instagram", "", "Someone liked your photo")) == .social)
        #expect(NoticeSorter.guess(notice("org.example.chat", "Anna", "Hi", sender: "Anna")) == .message)
        #expect(NoticeSorter.guess(notice("org.example.app", "Hello", "World")) == nil)
    }

    @Test func namesAnAppThatIOSDoesNotName() {
        #expect(PhoneNotice(app: "com.spotify.client", title: "a", text: "b", time: .now).source == "Spotify")
        #expect(PhoneNotice(app: "com.example.garden", appName: " Garden ", title: "a", text: "b", time: .now).source == "Garden")
        #expect(PhoneNotice(app: "", title: "a", text: "b", time: .now).source == "")
        #expect(PhoneNotice(app: "x", title: " ", text: "\n", time: .now).isEmpty)
    }
}

struct NoticeBoardTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func notice(_ app: String = "a", _ title: String = "Anna", _ text: String = "Hi", after seconds: Double = 0) -> PhoneNotice {
        PhoneNotice(app: app, appName: app.uppercased(), title: title, text: text, time: start + seconds)
    }

    private func take(_ board: inout NoticeBoard, _ notice: PhoneNotice, _ kind: NoticeKind?) -> NoticeBoard.Entry {
        board.take(notice, kind: kind, now: notice.time, calendar: utc)
    }

    @Test func letsThroughWhatMatters() {
        var board = NoticeBoard()
        #expect(take(&board, notice(), .message).verdict == .shown)
        #expect(take(&board, notice("b", "Sale", "Now"), .offer).verdict == .kindIsOff)
        #expect(take(&board, notice("c", "?", "?"), nil).verdict == .shown, "what nobody can tell may matter")
        board.set(.offer, passes: true)
        board.set(.message, passes: false)
        #expect(take(&board, notice("b", "Sale", "Again", after: 100), .offer).verdict == .shown)
        #expect(take(&board, notice("a", "Anna", "Hey", after: 100), .message).verdict == .kindIsOff)
        #expect(board.today(start + 200, calendar: utc) == (3, 2))
        #expect(board.today(start + 86_400, calendar: utc) == (0, 0))
        #expect(board.apps.map(\.id) == ["a", "b", "c"] && board.apps[0].name == "A")
    }

    @Test func somethingUrgentOfNoClearKindGetsThrough() {
        var board = NoticeBoard()
        var urgent = notice("a", "Pump", "Stopped")
        urgent.isUrgent = true
        #expect(take(&board, urgent, .other).verdict == .shown)
        #expect(take(&board, notice("a", "Tip", "Try this"), .other).verdict == .kindIsOff)
        urgent.title = "Sale"
        #expect(take(&board, urgent, .offer).verdict == .kindIsOff, "an advertisement stays one")
    }

    @Test func anAppsOwnRuleGoesFirst() {
        var board = NoticeBoard()
        board.set(.always, for: "shop")
        board.set(.never, for: "chat")
        #expect(!board.needsKind(notice("shop")) && !board.needsKind(notice("chat")) && board.needsKind(notice("other")))
        #expect(take(&board, notice("shop", "Sale"), nil).verdict == .shown)
        #expect(take(&board, notice("chat"), .message).verdict == .appIsOff)
        board.set(.byKind, for: "chat")
        #expect(board.rules == ["shop": .always])
        #expect(take(&board, notice("chat", after: 90), .message).verdict == .shown)
    }

    @Test func theSameWordsAreOneAndAPersonWhoGoesOnTakesOnePlace() {
        var board = NoticeBoard()
        let first = take(&board, notice(), .message)
        #expect(take(&board, notice(after: 5), .message).verdict == .again)
        let next = take(&board, notice("a", "Anna", "Are you there?", after: 10), .message)
        #expect(next.verdict == .shown && next.id == first.id, "on the watch it takes the place of the first")
        let later = take(&board, notice("a", "Anna", "Hello?", after: 60), .message)
        #expect(later.id != first.id)
        let other = take(&board, notice("a", "Ben", "Hello?", after: 61), .message)
        #expect(other.id != later.id)
        #expect(take(&board, notice("a", "Ben", "Hello?", after: 200), .message).verdict == .shown, "the same after a while")
        #expect(board.today(start + 300, calendar: utc).shown == 5 && board.today(start + 300, calendar: utc).held == 0)
        #expect(Set(board.entries.map(\.id)).count == board.entries.count)
    }

    @Test func remembersWhatWasMissedAndWhatThePersonSaid() throws {
        var board = NoticeBoard()
        let entry = take(&board, notice(), .message)
        board.missed(entry.id)
        board.missed(entry.id)
        #expect(board.entries[0].verdict == .missed && board.today(start, calendar: utc) == (0, 1))
        let wrong = take(&board, notice("b", "Dentist", "See you tomorrow", after: 10), .offer)
        board.correct(wrong.id, to: .plan)
        #expect(board.entries[0].kind == .plan && board.corrections.map(\.kind) == [.plan])
        for i in 0..<20 {
            let entry = take(&board, notice("c", "\(i)", "x", after: 100 + Double(i)), .offer)
            board.correct(entry.id, to: .news)
        }
        #expect(board.corrections.count == 12 && board.corrections[0].notice.title == "19")
        let kept = try JSONDecoder().decode(NoticeBoard.self, from: JSONEncoder().encode(board))
        #expect(kept == board)
    }

    @Test func waitsWhileTheIPhoneIsInUse() {
        var board = NoticeBoard()
        #expect(board.take(notice(), kind: .message, isInUse: true, now: start, calendar: utc).verdict == .shown)
        board.waitsWhileInUse = true
        #expect(board.take(notice("a", "Ben"), kind: .message, isInUse: true, now: start, calendar: utc).verdict == .inUse)
        #expect(board.take(notice("a", "Eva"), kind: .offer, isInUse: true, now: start, calendar: utc).verdict == .kindIsOff)
        #expect(board.take(notice("a", "Tom"), kind: .message, isInUse: false, now: start, calendar: utc).verdict == .shown)
    }

    @Test func forgetsWhatIsOldAndNeverRepeatsANumber() {
        var board = NoticeBoard(), numbers: Set<UInt32> = []
        for i in 0..<400 { numbers.insert(take(&board, notice("a", "\(i)", "x", after: Double(i) / 10), .message).id) }
        #expect(numbers.count == 400 && board.entries.count == 150)
        _ = take(&board, notice("a", "later", "x", after: 3 * 86_400), .message)
        #expect(board.entries.count == 1)
    }
}

struct NoticePromptTests {
    @Test func readsTheModelsAnswer() {
        #expect(NoticePrompt.kind(in: "offer") == .offer && NoticePrompt.kind(in: " Offer.\n") == .offer)
        #expect(NoticePrompt.kind(in: "Kind: delivery") == .delivery && NoticePrompt.kind(in: "messages") == .message)
        #expect(NoticePrompt.kind(in: "I cannot help with that") == nil && NoticePrompt.kind(in: "") == nil)
    }

    @Test func asksWithEverythingItKnows() {
        let notice = PhoneNotice(app: "org.example.shop", appName: "Shop", title: "Sale", text: String(repeating: "a", count: 900),
                                 sender: "Shop", time: .now)
        let question = NoticePrompt.question(notice)
        #expect(question.hasPrefix("App: Shop\nTitle: Sale\nFrom: Shop\nText: a") && question.count < 700)
        var board = NoticeBoard()
        let entry = board.take(PhoneNotice(app: "b", appName: "Clinic", title: "See you", text: "Tomorrow\nat nine", time: .now),
                               kind: .offer, now: .now)
        #expect(!NoticePrompt.instructions(board.corrections).contains("The owner sorted"))
        board.correct(entry.id, to: .plan)
        let instructions = NoticePrompt.instructions(board.corrections)
        #expect(instructions.hasSuffix("Clinic: See you - Tomorrow at nine -> plan"))
        for kind in NoticeKind.allCases { #expect(instructions.contains("\n\(kind.rawValue): ")) }
    }
}
