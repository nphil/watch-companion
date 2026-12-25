import Foundation
import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

/// A conversation with the pretend watch, past the introduction.
private struct Run {
    var wire = Wire()
    var phone = GarminConversation(phone: .test, options: tracing)
    var watch = PretendGarmin()
    private(set) var events: [WatchEvent] = []

    static var tracing: LinkOptions {
        var options = LinkOptions()
        options.isTracing = true
        return options
    }

    var tracing: LinkOptions { Self.tracing }

    init() {
        phone.open(packetSize: 147, now: 0)
        run(5)
    }

    mutating func run(_ seconds: Double = 2) {
        events += wire.run(&phone, &watch, seconds: seconds)
    }

    /// What the settings said since the last call.
    mutating func take() -> [SettingsEvent] {
        defer { events.removeAll() }
        return events.compactMap { if case .settings(let event) = $0 { event } else { nil } }
    }

    mutating func open(_ page: SettingsAddress?, seconds: Double = 2) -> [SettingsEvent] {
        _ = take()
        phone.askSettings(page, now: wire.now)
        run(seconds)
        return take()
    }

    mutating func page(_ number: Int?) throws -> SettingsPage {
        let events = open(number.map { SettingsAddress(page: $0) })
        return try #require(events.pages.last)
    }

    mutating func change(_ row: Int, _ change: SettingsChange, page: Int = PretendSettings.system,
                         seconds: Double = 2) throws -> (page: SettingsPage, message: SettingsMessage?, leaves: Bool) {
        _ = take()
        phone.changeSetting(page: page, row: row, to: change, now: wire.now)
        run(seconds)
        let answers = take().compactMap {
            if case .changed(let page, _, let message, let leaves) = $0 { (page, message, leaves) } else { nil }
        }
        return try #require(answers.last)
    }
}

extension [SettingsEvent] {
    fileprivate var pages: [SettingsPage] { compactMap { if case .page(let page, _) = $0 { page } else { nil } } }
}

struct SettingsTests {
    @Test func nothingIsAskedUntilAPageIsOpened() {
        let run = Run()
        #expect(run.watch.settingsAsked.allSatisfy { $0.has(8) }, "only the language")
    }

    @Test func theHomePageShowsWhatTheAppCanDraw() throws {
        var run = Run()
        let events = run.open(nil)
        let home = try #require(events.pages.last)
        #expect(events.contains { if case .page(_, isHome: true) = $0 { true } else { false } })
        #expect(home.title == "Watch Settings")
        #expect(home.rows.map(\.title) == ["Controls", "Sounds", "System", "Watch Face", "Alerts", "Gadgets",
                                           "Power Manager"], "no row that does nothing or leads to an empty page")
        #expect(home.rows[0].control == .header)
        #expect(home.rows[1].value == "Tones")
        #expect(home.rows[1].control == .link(SettingsAddress(page: 11)))
        #expect(home.rows[3].control == .plain, "only the watch changes it")
        #expect(home.rows[3].value == "Analog")
        #expect(home.rows[6].control == .link(SettingsAddress(page: 19, token: [8, 7])))
        #expect(events.contains { if case .answer(36352, false, _) = $0 { true } else { false } })
        #expect(events.contains { if case .answer(36352, true, _) = $0 { true } else { false } })
    }

    @Test func aPageHasEveryKindOfRow() throws {
        var run = Run()
        let page = try run.page(PretendSettings.system)
        let controls = Dictionary(uniqueKeysWithValues: page.rows.map { ($0.id, $0) })
        #expect(controls[7] == nil, "the hidden twin")
        #expect(controls[8]?.control == .decimal(SettingsNumber(Double(Float(155.4)), least: 66, most: 550,
                                                               step: Double(Float(0.1)), digits: 1)))
        #expect(controls[22] == nil, "a volume cannot be drawn")
        #expect(controls[2]?.control == .toggle(isOn: false, confirmation: nil))
        let sure = SettingsConfirmation(title: "Are you sure?", text: "This cannot be undone.", yes: "Yes", no: "No",
                                        isDestructive: true)
        #expect(controls[3]?.control == .toggle(isOn: true, confirmation: sure))
        #expect(controls[4]?.value == "12-Hour")
        #expect(controls[6]?.control == .choice(SettingsChoices([SettingsChoice("Metric", confirmation: sure),
                                                                SettingsChoice("Statute")], selected: 1)))
        #expect(controls[9]?.control == .wholeNumber(SettingsNumber(180, least: 100, most: 220, unit: "bpm")))
        #expect(controls[10]?.control == .wholeNumber(SettingsNumber(8000, least: 1000, most: 60_000)))
        #expect(controls[11]?.control == .duration(SettingsSpan(90, most: 3600)))
        #expect(controls[11]?.value == "1:30")
        #expect(controls[12]?.control == .timeOfDay(seconds: 81_000, is24Hour: true))
        #expect(controls[13]?.control == .date(SettingsDate(year: 2000, month: 2, day: 3),
                                               earliest: SettingsDate(year: 1920, month: 2, day: 3),
                                               latest: SettingsDate(year: 2020, month: 2, day: 3)))
        #expect(controls[14]?.control == .height(180, isImperial: false))
        #expect(controls[15]?.control == .text(SettingsText("Trail Watch", limit: 15)))
        #expect(controls[16]?.control == .text(SettingsText("2105", limit: 4, keyboard: .wholeNumber)))
        #expect(controls[17]?.control == .action(sure))
        #expect(controls[18]?.control == .action(nil))
        #expect(controls[19]?.isDisabled == true)
        #expect(controls[20]?.control == .plain)
        #expect(controls[21]?.control == .header)
    }

    @Test func everyKindOfChangeReachesTheWatch() throws {
        var run = Run()
        _ = try run.page(PretendSettings.system)
        let changes: [(Int, SettingsChange, String?)] = [
            (2, .toggle(true), nil), (4, .choose(2), "UTC"), (6, .choose(0), "Metric"), (8, .decimal(154), "154.0"),
            (9, .wholeNumber(182), "182"), (11, .duration(125), "2:05"), (12, .timeOfDay(3660), "1:01"),
            (13, .date(SettingsDate(year: 1999, month: 12, day: 31)), "12/31/1999"), (14, .height(182), "182"),
            (15, .text("Hill Watch"), nil), (16, .text("2096"), nil),
        ]
        var page = try run.page(PretendSettings.system)
        for (row, change, value) in changes {
            page = try run.change(row, change).page
            if let value { #expect(page.row(row)?.value == value, "row \(row)") }
        }
        #expect(page.row(2)?.control == .toggle(isOn: true, confirmation: nil))
        #expect(page.row(15)?.control == .text(SettingsText("Hill Watch", limit: 15)))
        #expect(page.row(16)?.control == .text(SettingsText("2096", limit: 4, keyboard: .wholeNumber)))
        let asked = run.watch.settingsAsked.count
        _ = try run.change(18, .press)
        #expect(run.watch.settingsAsked.count == asked + 1, "the press went out")
    }

    @Test func aRefusedChangeGoesBackWithTheWatchsWords() throws {
        var run = Run()
        _ = try run.page(PretendSettings.system)
        let refused = try run.change(23, .toggle(true))
        #expect(refused.page.row(23)?.control == .toggle(isOn: false, confirmation: nil))
        #expect(refused.message == SettingsMessage(title: "Not Now", text: "The watch is busy.", button: "OK"))
    }

    @Test func anUnansweredChangeGoesBack() throws {
        var run = Run()
        run.watch.settings.fates[2] = .silent
        _ = try run.page(PretendSettings.system)
        let unanswered = try run.change(2, .toggle(true), seconds: 8)
        #expect(unanswered.page.row(2)?.control == .toggle(isOn: false, confirmation: nil))
        #expect(unanswered.message == nil)
    }

    @Test func theWatchCanWantThePageReadAgainOrLeft() throws {
        var run = Run()
        _ = try run.page(PretendSettings.system)
        _ = run.take()
        run.phone.changeSetting(page: PretendSettings.system, row: 24, to: .toggle(true), now: run.wire.now)
        run.run()
        let events = run.take()
        #expect(events.pages.last?.row(24)?.title == "Mode Two", "read again")
        #expect(try run.change(25, .press).leaves)
    }

    // MARK: Menus

    private static let sure = SettingsConfirmation(title: "Are you sure?", text: "This cannot be undone.", yes: "Yes",
                                                   no: "No", isDestructive: true)

    @Test func aMenuLinkOpensItsPage() throws {
        var run = Run()
        let activities = try run.page(PretendSettings.activities)
        let order = SettingsAddress(page: PretendSettings.order)
        #expect(activities.menu == [SettingsMenuItem(id: 0, title: "Edit", does: .open(order))])
        #expect(try run.page(order.page).rows.count == 3)
    }

    @Test func anActivityOffersOnlyItsRemoval() throws {
        var run = Run()
        let menu = try run.page(PretendSettings.run).menu
        #expect(menu == [SettingsMenuItem(id: 0, title: "Remove from List", does: .act(Self.sure))],
                "no pairing item, nothing destructive, no number a pairing item shares")
        #expect(try run.page(PretendSettings.bike).menu?.first?.does == .act(nil))
    }

    @Test func removingAnActivityLeavesItsPageAndReadsTheListAgain() throws {
        var run = Run()
        _ = try run.page(PretendSettings.activities)
        _ = try run.page(PretendSettings.run)
        _ = run.take()
        run.phone.changeSetting(page: PretendSettings.run, row: 0, to: .menu, now: run.wire.now)
        run.run()
        let events = run.take()
        #expect(events.contains { if case .changed(_, _, nil, leaves: true) = $0 { true } else { false } })
        #expect(events.pages.map(\.number) == [PretendSettings.activities])
        #expect(events.pages.last?.rows.map(\.title) == ["Bike"])
        let chosen = run.watch.settingsAsked.compactMap { $0[10] }
        #expect(chosen.map { [$0.integer(1), $0.integer(2)] } == [[PretendSettings.run, 0]])
    }

    @Test func aRefusedRemovalStaysWithTheWatchsWords() throws {
        var run = Run()
        run.watch.settings.menuFate = .refused
        _ = try run.page(PretendSettings.run)
        let refused = try run.change(0, .menu, page: PretendSettings.run)
        #expect(!refused.leaves)
        #expect(refused.message == SettingsMessage(title: "Not Now"))
    }

    @Test func pairingAndDestructiveItemsAreNeverSent() throws {
        var run = Run()
        _ = try run.page(PretendSettings.run)
        for item in [3, 4, 5, 6, 7, 99] {
            run.phone.changeSetting(page: PretendSettings.run, row: item, to: .menu, now: run.wire.now)
        }
        run.run(5)
        #expect(!run.watch.settingsAsked.contains { $0.has(10) })
    }

    @Test func noMenuItemIsChosenOnAnAppsPageOrOutsideAnActivity() throws {
        var watch = PretendSettings()
        for number in [PretendSettings.appPage, 87] {
            watch.pages[number] = PretendSettings.Page("Page", [], menu: [PretendSettings.MenuItem(1, 7, "Delete")])
            let definition = try #require(watch.definition(of: number))
            #expect(SettingsPages.press(1, of: definition) == nil)
            #expect(SettingsPages.page(definition, values: [:]).menu == nil)
        }
    }

    // MARK: Lists to put in order

    private static func order(_ events: [SettingsEvent]) -> [[Int]] {
        events.compactMap { event in
            let page: SettingsPage? = switch event {
            case .page(let page, _), .changed(let page, _, _, _): page
            default: nil
            }
            if case .list(let list)? = page?.row(1)?.control { return list.items.map(\.id) }
            return nil
        }
    }

    @Test func aListShowsWhatMayBeRemoved() throws {
        var run = Run()
        let page = try run.page(PretendSettings.order)
        #expect(page.rows.map(\.title) == ["Favorites", "", "More"])
        let lists = page.rows.compactMap { if case .list(let list) = $0.control { list } else { nil } }
        #expect(lists.map { $0.items.map(\.isRemovable) } == [[true, true, true], [true, false], [false]])
        #expect(lists.map(\.confirmation) == [Self.sure, nil, nil])
    }

    @Test func anItemGoesToTheEndAndBack() throws {
        var run = Run()
        _ = try run.page(PretendSettings.order)
        _ = run.take()
        for (place, order) in [(2, [12, 13, 11]), (0, [11, 12, 13])] {
            run.phone.changeSetting(page: PretendSettings.order, row: 1, to: .move(item: 11, to: place),
                                    now: run.wire.now)
            run.run()
            #expect(run.watch.settings.order(1, of: PretendSettings.order) == order)
            let shown = Self.order(run.take())
            #expect(shown.count == 2 && shown.allSatisfy { $0 == order }, "after the answer and read again")
        }
    }

    @Test func twoQuickMovesNeverJumpBack() throws {
        var run = Run()
        _ = try run.page(PretendSettings.order)
        _ = run.take()
        run.phone.changeSetting(page: PretendSettings.order, row: 1, to: .move(item: 11, to: 2), now: run.wire.now)
        run.phone.changeSetting(page: PretendSettings.order, row: 1, to: .move(item: 13, to: 0), now: run.wire.now)
        run.run(5)
        #expect(run.watch.settings.order(1, of: PretendSettings.order) == [13, 12, 11])
        let shown = Self.order(run.take())
        #expect(!shown.isEmpty && shown.allSatisfy { $0 == [13, 12, 11] })
    }

    @Test(arguments: [PretendSettings.Fate.refused, .silent])
    func aMoveNotTakenGoesBackAndDropsTheNext(fate: PretendSettings.Fate) throws {
        var run = Run()
        run.watch.settings.fates[11] = fate
        _ = try run.page(PretendSettings.order)
        _ = run.take()
        run.phone.changeSetting(page: PretendSettings.order, row: 1, to: .move(item: 11, to: 2), now: run.wire.now)
        run.phone.changeSetting(page: PretendSettings.order, row: 1, to: .move(item: 13, to: 0), now: run.wire.now)
        run.run(10)
        let shown = Self.order(run.take())
        #expect(!shown.isEmpty && shown.allSatisfy { $0 == [11, 12, 13] })
        #expect(run.watch.settingsAsked.compactMap { $0[5] }.count == 1)
    }

    @Test func onlyWhatMayBeRemovedIsRemoved() throws {
        var run = Run()
        _ = try run.page(PretendSettings.order)
        for (row, item) in [(2, 22), (3, 31), (1, 99), (1, 12)] {
            run.phone.changeSetting(page: PretendSettings.order, row: row, to: .delete(item: item), now: run.wire.now)
            run.run()
        }
        #expect(run.watch.settingsAsked.compactMap { $0[5]?.integer(2) } == [12])
        #expect(run.watch.settings.order(1, of: PretendSettings.order) == [11, 13])
        #expect(Self.order(run.take()).last == [11, 13])
    }

    // MARK: Controls: a list, and what can join it

    private static func list(_ page: SettingsPage) -> [SettingsListItem] {
        for row in page.rows { if case .list(let list) = row.control { return list.items } }
        return []
    }

    private static func addable(_ page: SettingsPage) -> [Int] {
        page.rows.compactMap { if case .addable = $0.control { $0.id } else { nil } }
    }

    @Test func controlsShowWhatIsThereAndWhatCanJoin() throws {
        var run = Run()
        let page = try run.page(PretendSettings.controls)
        #expect(Self.list(page).map(\.id) == [1014, 1000, 1011, 1099])
        #expect(Self.list(page).map(\.isRemovable) == [true, false, true, true])
        #expect(Self.list(page).map(\.symbol) == ["timer", "power", "flashlight.on.fill", nil])
        #expect(Self.addable(page) == [2013, 2019])
        let stopwatch = SettingsListItem(id: 1013, title: "Stopwatch", isRemovable: true, symbol: "stopwatch")
        #expect(page.row(2013)?.control == .addable(stopwatch))
    }

    @Test func anAddedControlMovesUpAtOnceAndIsReadAgain() throws {
        var run = Run()
        let page = try run.page(PretendSettings.controls)
        let shown = page.applying(.add, to: 2013)
        #expect(Self.list(shown).map(\.id) == [1014, 1000, 1011, 1099, 1013])
        #expect(Self.addable(shown) == [2019])
        #expect(Self.addable(shown.applying(.add, to: 2019)) == [])
        #expect(!shown.applying(.add, to: 2019).rows.contains { $0.control == .header }, "nothing left under it")

        _ = run.take()
        let asked = run.watch.settingsAsked.count
        run.phone.changeSetting(page: PretendSettings.controls, row: 2013, to: .add, now: run.wire.now)
        run.run()
        let sent = Array(run.watch.settingsAsked.dropFirst(asked))
        let change = try #require(sent.first?[5])
        #expect(change.integer(1) == PretendSettings.controls && change.integer(2) == 2013)
        #expect((3...15).allSatisfy { !change.has($0) }, "the bare row")
        #expect(sent.dropFirst().map { [$0.has(1), $0.has(3)] } == [[true, false], [false, true]], "page, values")
        let pages = run.take().pages
        #expect(Self.list(try #require(pages.last)).map(\.id) == [1014, 1000, 1011, 1099, 1013])
    }

    @Test func aControlTheWatchDoesNotTakeGoesBack() throws {
        var run = Run()
        run.watch.settings.fates[2013] = .refused
        let before = try run.page(PretendSettings.controls)
        let refused = try run.change(2013, .add, page: PretendSettings.controls)
        #expect(refused.page == before)
    }

    @Test func aRemovedControlCanBeAddedAgain() throws {
        var run = Run()
        _ = try run.page(PretendSettings.controls)
        _ = run.take()
        run.phone.changeSetting(page: PretendSettings.controls, row: 0, to: .delete(item: 1011), now: run.wire.now)
        run.run()
        let page = try #require(run.take().pages.last)
        #expect(Self.list(page).map(\.id) == [1014, 1000, 1099])
        #expect(Self.addable(page) == [2013, 2019, 2011])
        run.phone.changeSetting(page: PretendSettings.controls, row: 2011, to: .add, now: run.wire.now)
        run.phone.changeSetting(page: PretendSettings.controls, row: 0, to: .move(item: 1011, to: 0),
                                now: run.wire.now)
        run.run(5)
        #expect(run.watch.settings.order(0, of: PretendSettings.controls) == [1011, 1014, 1000, 1099])
        run.phone.changeSetting(page: PretendSettings.controls, row: 0, to: .delete(item: 1000), now: run.wire.now)
        run.run()
        #expect(run.watch.settings.order(0, of: PretendSettings.controls).contains(1000), "it cannot go")
    }

    @Test func aBareRowElsewhereIsNoOffer() throws {
        var watch = PretendSettings()
        watch.pages[7] = PretendSettings.Page("Page", [PretendSettings.Row(2013, "Stopwatch", .addable(picture: 13))])
        let definition = try #require(watch.definition(of: 7))
        #expect(SettingsPages.page(definition, values: [:]).rows.isEmpty)
    }

    @Test func aLinkLostBetweenMovesSendsNoneAgain() {
        var watch = PretendGarmin()
        watch.settings.fates[11] = .silent
        var (keeper, now) = connected(&watch)
        _ = keeper.askSettings(SettingsAddress(page: PretendSettings.order), now: now)
        now = run(&keeper, &watch, from: now, seconds: 2)
        _ = keeper.changeSetting(page: PretendSettings.order, row: 1, to: .move(item: 11, to: 2), now: now)
        _ = keeper.changeSetting(page: PretendSettings.order, row: 1, to: .move(item: 13, to: 0), now: now)
        now = run(&keeper, &watch, from: now, seconds: 2)
        keeper.dropped(now: now)
        (keeper, now) = connected(&watch)
        _ = keeper.askSettings(SettingsAddress(page: PretendSettings.order), now: now)
        _ = run(&keeper, &watch, from: now, seconds: 8)
        #expect(watch.settingsAsked.compactMap { $0[5] }.count == 1)
        let events = keeper.takeEvents().compactMap { if case .settings(let event) = $0 { event } else { nil } }
        #expect(Self.order(events).last == [11, 12, 13])
    }

    @Test func changedValuesAreReported() throws {
        var run = Run()
        _ = try run.page(PretendSettings.system)
        run.watch.sayValuesChanged()
        run.run()
        #expect(run.take().contains(.valuesChanged))
        run.phone.refreshSettings(page: PretendSettings.system, now: run.wire.now)
        run.run()
        #expect(!run.take().pages.isEmpty)
    }

    @Test func anEmptyPageSaysSo() throws {
        var run = Run()
        let page = try run.page(PretendSettings.empty)
        #expect(page.rows.isEmpty)
        #expect(page.emptyText == "No Settings")
        #expect(try run.page(13).emptyText == "To be set up elsewhere.", "never blank")
    }

    /// The row of the first page that leads to the notifications shows what comes through.
    @Test func theFirstPageSaysWhichNotificationsComeThrough() throws {
        var run = Run()
        let home = try run.page(nil)
        let row = try #require(home.rows.first { $0.title == "Alerts" })
        #expect(row.valuePage == SettingsAddress(page: PretendSettings.messages) && row.value == nil)
        let messages = try run.page(PretendSettings.messages)
        #expect(messages.summary == "Calls, Texts, Apps")
        #expect(home.taking(summaryOf: messages).row(row.id)?.value == "Calls, Texts, Apps")
        let off = try run.change(0, .toggle(false), page: PretendSettings.messages).page
        #expect(off.summary == "Off")
        #expect(home.taking(summaryOf: off).row(row.id)?.value == "Off")
        let system = try run.page(PretendSettings.system)
        #expect(system.summary == nil && home.taking(summaryOf: system) == home)
    }

    /// The page of an installed app crashes the watch.
    @Test func thePageOfAnAppIsNeverAsked() throws {
        var run = Run()
        let home = try run.page(nil)
        #expect(!home.rows.contains { $0.title == "Trial App" })
        let address = SettingsAddress(page: PretendSettings.appPage)
        #expect(run.open(address) == [.unavailable(address)])
        run.phone.refreshSettings(page: PretendSettings.appPage, now: run.wire.now)
        run.phone.changeSetting(page: PretendSettings.appPage, row: 1, to: .press, now: run.wire.now)
        run.run(10)
        let numbers = run.watch.settingsAsked.compactMap { $0[1]?.integer(1) ?? $0[3]?.integer(1) ?? $0[5]?.integer(1) }
        #expect(!numbers.contains { $0 & 0xFFFF == 142 })
        #expect(!run.watch.hasCrashed)
    }

    @Test func noQuestionCanBeMadeAboutAnAppsPage() {
        var questions = SettingsExchange(locale: "en_US")
        questions.ask(SettingsAddress(page: PretendSettings.appPage))
        questions.refresh(PretendSettings.appPage)
        questions.change(page: PretendSettings.appPage, row: 1, to: .press)
        #expect(questions.next()?.message == nil)
    }

    @Test func questionsGoOneAtATime() {
        var run = Run()
        run.watch.settings.silentOn = [11]
        _ = run.take()
        run.phone.askSettings(SettingsAddress(page: 11), now: run.wire.now)
        run.phone.askSettings(SettingsAddress(page: PretendSettings.system), now: run.wire.now)
        run.run(5)
        #expect(run.take().isEmpty, "the second waits for the first")
        run.run(3)
        let events = run.take()
        #expect(events.first == .unavailable(SettingsAddress(page: 11)))
        #expect(events.pages.map(\.number) == [PretendSettings.system])
    }

    @Test func aSyncGoesFirst() {
        var run = Run()
        _ = run.take()
        run.phone.startSync(marksSynced: false, wish: { _ in .ignore }, now: run.wire.now)
        run.phone.askSettings(nil, now: run.wire.now)
        run.run(5)
        let kinds: [String] = run.events.compactMap {
            switch $0 {
            case .sync(.finished): "synced"
            case .settings(.page): "page"
            default: nil
            }
        }
        #expect(kinds == ["synced", "page"])
    }

    @Test func theJournalHoldsNoSettingsOrCalendar() throws {
        var run = Run()
        _ = try run.page(PretendSettings.system)
        run.watch.askCalendar(from: 1000, to: 2000)
        run.run()
        run.phone.answerCalendar(run.calendarRequest, with: [
            CalendarEvent(title: "Dentist", start: Date(timeIntervalSince1970: 1500),
                          end: Date(timeIntervalSince1970: 1600)),
        ])
        run.run()
        let traced = run.events.compactMap { if case .trace(let line, _) = $0 { line } else { nil } }.joined()
        for word in ["System", "Trail Watch", "Dentist"] {
            let hex = Array(word.utf8).map { String(format: "%02x", $0) }.joined()
            #expect(!traced.contains(hex), "\(word)")
        }
        // The lines that may leave the phone hold no message's bytes at all, so no name either.
        let live = run.events.compactMap { if case .trace(_, let live) = $0 { live } else { nil } }
        #expect(!live.isEmpty)
        #expect(live.allSatisfy { $0.wholeMatch(of: /[<>] [^()]+ ([0-9a-f]{6} )?\(\d+ bytes\)/) != nil })
    }

    // MARK: A lost link

    private func connected(_ watch: inout PretendGarmin) -> (LinkKeeper, Double) {
        var keeper = LinkKeeper.test()
        keeper.start()
        keeper.radio(isOn: true)
        keeper.connected(now: 0)
        keeper.channelsOpened(packetSize: 147, now: 0)
        let now = run(&keeper, &watch, from: 0, seconds: 5)
        _ = keeper.takeEvents()
        return (keeper, now)
    }

    private func run(_ keeper: inout LinkKeeper, _ watch: inout PretendGarmin, from start: Double,
                     seconds: Double) -> Double {
        var now = start
        while true {
            var moved = false
            while let packet = keeper.nextPacket(now: now) {
                moved = true
                watch.receive(packet.bytes, now: now)
            }
            while let packet = watch.nextPacket(now: now) {
                moved = true
                keeper.receive(Packet(packet), now: now)
            }
            if moved { continue }
            guard let next = [keeper.deadline, watch.deadline].compactMap(\.self).min(), next <= start + seconds else {
                return start + seconds
            }
            now = max(next, now)
        }
    }

    private func lostPages(_ keeper: inout LinkKeeper) -> [Int] {
        keeper.takeEvents().compactMap { if case .settings(.lost(let page)) = $0 { page } else { nil } }
    }

    @Test(arguments: [2.0, 9.0]) func aLinkLostOverAPageQuestionIsReported(after: Double) {
        var watch = PretendGarmin()
        watch.settings.crashesOn = [19]
        var (keeper, now) = connected(&watch)
        let asked = keeper.askSettings(SettingsAddress(page: 19), now: now)
        #expect(asked)
        now = run(&keeper, &watch, from: now, seconds: after)
        #expect(watch.hasCrashed)
        keeper.dropped(now: now)
        #expect(lostPages(&keeper) == [19])
    }

    @Test func otherLossesBlameNoPage() {
        var watch = PretendGarmin()
        var (keeper, now) = connected(&watch)
        _ = keeper.askSettings(nil, now: now)
        now = run(&keeper, &watch, from: now, seconds: 2)
        keeper.dropped(now: now)  // long answered
        #expect(lostPages(&keeper).isEmpty)

        watch.settings.silentOn = [11]
        (keeper, now) = connected(&watch)
        _ = keeper.askSettings(SettingsAddress(page: 11), now: now)
        keeper.restart()  // we hang up ourselves
        keeper.dropped(now: now)
        #expect(lostPages(&keeper).isEmpty)
    }

    // MARK: Calendar

    @Test func theCalendarIsAnsweredAsAsked() throws {
        var run = Run()
        run.watch.askCalendar(from: 1000, to: 9000, title: 7, place: 3, notes: 0, events: 2)
        run.run()
        let request = run.calendarRequest
        #expect(request.from == Date(timeIntervalSince1970: 1000) && request.maxEvents == 2)
        let at = { (seconds: Double) in Date(timeIntervalSince1970: seconds) }
        run.phone.answerCalendar(request, with: [
            CalendarEvent(title: "Third", start: at(5000), end: at(5100)),
            CalendarEvent(title: "Zoë Zoë", place: "Café", notes: "Bring it", start: at(2000), end: at(2100)),
            CalendarEvent(title: "Second", start: at(3000), end: at(3100), isAllDay: true),
        ])
        run.run()
        let answer = try #require(run.watch.calendarAnswers.last?[2])
        #expect(answer.number(1) == 1)
        let events = answer.list(2)
        #expect(events.map { $0.text(2) } == ["Zoë Zo", "Second"])
        #expect(events[0].text(3) == "Caf", "no half a letter")
        #expect(!events[0].has(4))
        #expect(events[0].number(5) == 2000 && events[0].number(6) == 2100 && !events[0].has(7))
        #expect(events[1].number(7) == 1)
    }

    @Test func noCalendarIsFineWithoutEvents() throws {
        var run = Run()
        run.watch.askCalendar(from: 1000, to: 9000)
        run.run()
        run.phone.answerCalendar(run.calendarRequest, with: [])
        run.run()
        let answer = try #require(run.watch.calendarAnswers.last?[2])
        #expect(answer.number(1) == 1 && answer.list(2).isEmpty)
    }

    // MARK: The real watch

    /// Later report, with the pages of what is on the watch.
    static let onWatch = RecordingTests.folder.appending(path: "reports/settings-answers.json")

    private static func answered(_ url: URL) throws -> [Int: SettingsPage] {
        let answers = try JSONDecoder().decode([String: [String: Data]].self, from: Data(contentsOf: url))
        var pages: [Int: SettingsPage] = [:]
        for (number, answer) in answers {
            let definition = try #require(Fields([UInt8](answer["page"] ?? Data())[...])?[42]?[2]?.list(2).first)
            let told = Fields([UInt8](answer["values"] ?? Data())[...])?[42]?[4]?[2]?.list(4) ?? []
            let values = Dictionary(told.map { ($0.integer(1) ?? 0, $0) }) { $1 }
            pages[Int(number) ?? -1] = SettingsPages.page(definition, values: values)
        }
        return pages
    }

    /// Nothing of the real answers is compared with words or numbers of theirs.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: onWatch.path())))
    func theRealControlsCanBeOrderedAddedAndRemoved() throws {
        let pages = try Self.answered(Self.onWatch)
        let controls = try #require(pages[PretendSettings.controls])
        let items = Self.list(controls), more = Self.addable(controls)
        #expect(!items.isEmpty && !more.isEmpty)
        #expect(items.contains { $0.isRemovable } && items.contains { !$0.isRemovable })
        #expect(items.allSatisfy { $0.symbol != nil }, "a control without a symbol")
        for row in controls.rows {
            if case .addable(let item) = row.control {
                #expect(item.symbol != nil, "a control without a symbol")
                #expect(!items.contains { $0.id == item.id }, "not twice")
            }
        }
        #expect(!controls.rows.contains { $0.control == .plain })
        let glances = try #require(pages[164])
        #expect(glances.menu?.contains { if case .open = $0.does { true } else { false } } == true)
        #expect(!glances.rows.contains { $0.control == .plain && $0.value == nil })
    }

    /// Glances, activities and an activity's data screens: what stands on the watch in order, and what can be added.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: onWatch.path())))
    func theRealListsToEditAreUnderstood() throws {
        let pages = try Self.answered(Self.onWatch)
        guard let glances = pages[165] else { return }  // an older report
        #expect(!Self.list(glances).isEmpty && !Self.addable(glances).isEmpty)
        let activities = try #require(pages[146]).rows.compactMap { row in
            if case .list(let list) = row.control { list.items } else { nil }
        }
        #expect(activities.count == 2 && activities.allSatisfy { !$0.isEmpty })
        #expect(activities[0].allSatisfy(\.isRemovable) && !activities[1].contains(where: \.isRemovable))
        let more = try #require(pages[145])
        #expect(more.rows.count > 50 && more.rows.allSatisfy { if case .action = $0.control { true } else { false } })
        #expect(Self.list(try #require(pages[2_555_997])).allSatisfy(\.isRemovable))
    }

    /// The real watch's answers hold its owner's profile: they are read in place and never copied here.
    static let interview = RecordingTests.folder.appending(path: "interview-2026-12-23.json")
    /// The report of the app: each page as he opened it, with its values.
    static let report = RecordingTests.folder.appending(path: "settings-answers-2026-12-23.json")

    @Test(.enabled(if: FileManager.default.fileExists(atPath: report.path())))
    func noPageOfTheRealWatchIsADeadEnd() throws {
        let pages = try Self.answered(Self.report)
        #expect(pages.count == 20)
        let home = try #require(pages[SettingsPages.home])
        let reached = Set(pages.values.flatMap(\.rows).compactMap { row -> Int? in
            if case .link(let address) = row.control { address.page } else { nil }
        })
        for page in pages.values where page.number == home.number || reached.contains(page.number) {
            #expect(!page.rows.isEmpty, "\(page.title) is empty")
            #expect(!page.rows.contains { $0.control == .plain && $0.value == nil }, "\(page.title) has a dead row")
        }
        #expect(!home.rows.contains { $0.title == "Safety" })
        let notices = try #require(home.rows.first { $0.valuePage != nil }?.valuePage)
        #expect(pages[notices.page]?.summary == "Calls, Texts, Apps")
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: interview.path())))
    func everyPageOfTheRealWatchIsUnderstood() throws {
        struct Answer: Decodable {
            var question: String
            var answer: String
        }
        var pages = 0, unknownKinds: Set<Int> = [], unknownLinks: Set<Int> = [], appLinks = 0
        for entry in try JSONDecoder().decode([Answer].self, from: Data(contentsOf: Self.interview))
        where entry.question.hasPrefix("page") {
            let bytes = try #require(Data(base64Encoded: entry.answer))
            for definition in Fields([UInt8](bytes)[...])?[42]?[2]?.list(2) ?? [] {
                pages += 1
                for row in definition.list(5) {
                    let kind = row.integer(2) ?? 0
                    if !SettingsPages.knownRowKinds.contains(kind) { unknownKinds.insert(kind) }
                    if let link = row[9]?.integer(1), !(0...15).contains(link) { unknownLinks.insert(link) }
                }
                for row in SettingsPages.page(definition, values: [:]).rows {
                    if case .link(let address) = row.control, SettingsPages.isForbidden(address.page) { appLinks += 1 }
                }
            }
        }
        #expect(pages > 0)
        #expect(unknownKinds.isEmpty)
        #expect(unknownLinks.isEmpty)
        #expect(appLinks == 0)
    }
}

extension Run {
    fileprivate var calendarRequest: CalendarRequest {
        events.compactMap { if case .calendar(let request) = $0 { request } else { nil } }.last
            ?? CalendarRequest(id: 0, from: .distantPast, to: .distantFuture, maxEvents: 0, titleBytes: 0,
                               placeBytes: 0, notesBytes: 0)
    }
}
