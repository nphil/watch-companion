import AppCore
import Faces
import ScreenData
import SwiftUI
import WatchLink

/// The watch itself: its face, its battery, finding it, where its data goes, its settings, and what it runs.
struct WatchView: View {
    var book: Book
    var link: LinkModel
    var home: HomeModel
    var health: HealthModel
    /// A widget asked for the battery.
    @Binding var goal: Goal?

    @State private var battery: BatteryPage?
    /// The battery's history was asked for once, with or without an answer.
    @State private var isRead = false
    @State private var answer: String?
    @State private var asksToRemove = false
    @State private var path: [Page] = []
    /// The picture of the face is there.
    @State private var isDrawn = false
    @Namespace private var zoom
    @Environment(\.scenePhase) private var phase

    enum Page: Hashable {
        case battery, home, health, history, test, logs, notices, noticeTrial, noticeLog, faces, city
        case face(String)
        case settings(SettingsAddress, title: String)
        case choices(page: Int, row: Int)
    }

    var body: some View {
        let waits: [Bool] = [book.watch.isConnected, book.settings.isLoaded, phase == .active]
        NavigationStack(path: $path) { overview }
            .modifier(WatchSays(model: book.settings))
            .task(id: waits) { openSettings() }
            .task { book.refreshCalendar() }
            .task(id: book.edition) { await load() }
            .task { await showAsked() }
            .task(id: goal) { await follow() }
            .onChange(of: HistoryModel.shared.isAsked, initial: true) { comeUpHistory() }
            .onChange(of: book.isAskedForFaces, initial: true) { comeUpFaces() }
            .modifier(FeedsFaces(book: book))
            .settles("watch", when: isRead && (isDrawn || !book.takesFaces))
    }

    // Cut small, with the types written out: in one piece Apple's compiler gives up on this page.

    private var overview: some View {
        ScrollView { sections }
            .fadesUnderBar()
            .background { Ground() }
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await pull() }
            .modifier(Answer(text: $answer))
            .confirmationDialog("Its data stays on this iPhone.", isPresented: $asksToRemove, titleVisibility: .visible) {
                Button("Remove watch", role: .destructive) { link.removeWatch() }
            }
            .navigationDestination(for: Page.self) { page in destination(page) }
    }

    private var sections: some View {
        VStack(spacing: 0) {
            head
            SectionTitle("Sync")
            syncCard
            SectionTitle("Settings")
            settingsRows
            softwareCard
            lastCard
        }
        .buttonStyle(PressStyle())
        .padding(.horizontal, 16).padding(.top, 44).padding(.bottom, 24)
    }

    @ViewBuilder
    private var head: some View {
        let watch: Book.Watch = book.watch
        PageTitle(watch.name).padding(.bottom, 16)
        if book.takesFaces {
            WatchHead(book: book, open: { path.append(.faces) }, drawn: { isDrawn = true }).padding(.bottom, 18)
        }
        if let percent = watch.battery {
            BatteryCard(percent: percent, page: battery, fact: book.takesFaces ? nil : watch.fact) { path.append(.battery) }
        }
        FindButton(isAway: !watch.isConnected, ringingUntil: watch.ringingUntil) { find() }
            .padding(.top, 12)
    }

    private var syncCard: some View {
        Card {
            Button { path.append(.home) } label: { HomeRow(state: book.watch.home, words: book.words) }
            healthRow
            historyRow
        }
    }

    private var historyRow: some View {
        let since: String = HistoryModel.shared.since(book)
        return Button { path.append(.history) } label: {
            Row("clock.arrow.circlepath", "History", since, isLink: true)
        }
    }

    @ViewBuilder
    private var healthRow: some View {
        if health.isAvailable && (book.isSample || !health.kinds.isEmpty) {
            Button { path.append(.health) } label: { Row("heart.text.square", "Apple Health", healthTime, isLink: true) }
        }
    }

    private var settingsRows: some View {
        var number: Int = 0
        if let first: SettingsPage = book.settings.firstPage { number = first.number }
        let rows: [SettingsRow] = book.settings.firstRows
        return SettingsRows(book: book, page: number, rows: rows, open: open, choose: choose, answer: $answer) {
            noticesRow
            CalendarRow(book: book)
            RingRow()
        }
    }

    @ViewBuilder
    private var noticesRow: some View {
        if book.noticeSettings != nil {
            let row = SettingsRow(id: 0, title: "iPhone notifications", value: book.notices.mode.title, control: .plain)
            Button { path.append(.notices) } label: { SettingsLine(row: row, mark: "chevron.right") }
        }
    }

    private var lookRow: some View {
        let clock: String = (ClockFace(rawValue: Look.shared.choice.clock) ?? .atelier).name
        return Button { book.isChoosingLook = true } label: { Row("paintpalette", "Look", clock, isLink: true) }
    }

    @ViewBuilder
    private var softwareCard: some View {
        if let software: String = book.watch.software {
            Card { Row("info.circle", "Software", software) }.padding(.top, 30)
        }
    }

    private var lastCard: some View {
        Card {
            lookRow
            Button { path.append(.test) } label: { Row("checklist", "Test", "", isLink: true) }
            removeButton
        }
        .padding(.top, 12)
    }

    @ViewBuilder
    private var removeButton: some View {
        if !book.isSample {
            Button(role: .destructive) { asksToRemove = true } label: {
                Text("Remove watch").foregroundStyle(Color.bad)
                    .frame(maxWidth: .infinity, minHeight: 60).contentShape(.rect)
            }
        }
    }

    @ViewBuilder
    private func destination(_ page: Page) -> some View {
        switch page {
        case .battery: batteryPage
        case .faces: FacesView(book: book, zoom: zoom) { path.append(.face($0)) }
        case .face(let id): facePage(id)
        case .city: CityList(book: book)
        case .home: HomeView(book: book, home: home)
        case .health: HealthView(book: book, health: health)
        case .history: HistoryView(book: book, history: .shared)
        case .test: TestView(link: link, trial: link.trial)
        case .logs: LogsView(logs: .shared)
        case .notices: NoticesView(book: book) { path.append($0) }
        case .noticeLog: NoticeLogView(book: book)
        case .noticeTrial: NoticeTrialView(link: link)
        case .settings(let address, let title): settingsPage(address, title: title)
        case .choices(let page, let row): ChoicesView(book: book, page: page, row: row)
        }
    }

    @ViewBuilder
    private var batteryPage: some View {
        if let battery {
            BatteryView(page: battery, percent: book.watch.battery, words: book.words, today: book.today)
        }
    }

    @ViewBuilder
    private func facePage(_ id: String) -> some View {
        if let design: FaceDesign = book.faces.design(id) {
            FaceView(book: book, design: design) { path.append(.city) }
                .navigationTransition(.zoom(sourceID: id, in: zoom))
        }
    }

    private func settingsPage(_ address: SettingsAddress, title: String) -> SettingsView {
        SettingsView(book: book, address: address, title: title, open: open,
                     choose: { path.append(.choices(page: $0, row: $1)) })
    }

    private func find() {
        if book.watch.ringingUntil != nil { return book.stopRinging() }
        Task { if !(await book.ring()) { answer = "Watch not connected" } }
    }

    private func pull() async {
        let result: Book.SyncResult = await book.sync()
        answer = result.words
    }

    private func follow() async {
        guard goal == .battery else { return }
        while !isRead {
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled { return }
        }
        path = battery == nil ? [] : [.battery]
        goal = nil
    }

    private func comeUpHistory() {
        guard HistoryModel.shared.isAsked else { return }
        path = [.history]
        HistoryModel.shared.isAsked = false
    }

    private func comeUpFaces() {
        guard book.isAskedForFaces else { return }
        if book.takesFaces { path = [.faces] }
        book.isAskedForFaces = false
    }

    private func openSettings() {
        if book.watch.isConnected, phase == .active { book.settings.openFirst() }
    }

    private func load() async {
        battery = await book.read { try $0.battery() } ?? nil
        isRead = true
        await HistoryModel.shared.refresh()
        await health.refresh()
    }

    /// When Apple Health last got something.
    private var healthTime: String {
        book.isSample ? book.words.time(book.now - 3) : health.lastWritten.map { book.words.time($0) } ?? ""
    }

    private func open(_ address: SettingsAddress, title: String) {
        path.append(.settings(address, title: title))
    }

    /// A choice on the first page, which is the Watch page itself.
    private func choose(row: Int) {
        if let page = book.settings.firstPage?.number { path.append(.choices(page: page, row: row)) }
    }

    private func showAsked() async {
        let address = SettingsAddress(page: SampleSettings.system)
        let system = Page.settings(address, title: "System")
        switch Show.asked.page {
        case "settings", "wheel": path = [system]
        case "reorder": path = [.settings(SettingsAddress(page: SampleSettings.order), title: "Reorder")]
        case "remove": path = [.settings(SettingsAddress(page: SampleSettings.run), title: "Run")]
        case "controls":
            let controls = SettingsAddress(page: SampleSettings.controls)
            path = [.settings(controls, title: "Controls")]
            // With a value: one of those that could join has just done so.
            if Show.asked.value != nil {
                book.settings.open(controls)
                book.settings.change(page: controls.page, row: SampleSettings.addable, to: .add)
            }
        case "choices":
            book.settings.open(address)  // the page below never appears here, so it would not ask
            path = [system, .choices(page: address.page, row: SampleSettings.longChoice)]
        case "faces": path = [.faces]
        case "face", "facevalues", "facesending", "facefirst": path = [.faces, .face(SampleFaces.asked)]
        case "facehome": path = [.faces, .face(SampleFaces.askedHome)]
        case "home": path = [.home]
        case "health": path = [.health]
        case "history": path = [.history]
        case "test": path = [.test]
        case "logs": path = [.test, .logs]
        case "notices": path = [.test, .noticeTrial]
        case "notifications", "notificationsnew": path = [.notices]
        case "noticelog": path = [.notices, .noticeLog]
        case "battery":
            while battery == nil { try? await Task.sleep(for: .milliseconds(50)) }
            path = [.battery]
        default: break
        }
    }
}

/// The switch that lets the watch read the iPhone's calendar.
private struct CalendarRow: View {
    var book: Book

    var body: some View {
        let isOn = Binding<Bool>(get: { book.hasCalendar }, set: { book.setCalendar($0) })
        SwitchRow(title: "Calendar", note: note, isOn: isOn)
    }

    private var note: String? {
        if book.isCalendarRefused { return "Not allowed" }
        return nil
    }
}

/// Rings this iPhone the way the watch does, to hear that it gets through silent mode.
private struct RingRow: View {
    private let ringer = Ringer.shared

    var body: some View {
        let rings: Bool = ringer.isRinging
        Button { rings ? ringer.stop(by: .person) : ringer.test() } label: {
            HStack(spacing: 12) {
                Text("Find iPhone").foregroundStyle(Color.ink)
                Spacer(minLength: 0)
                Text(rings ? "Stop" : "Test").fontWeight(.semibold).foregroundStyle(rings ? Color.sun : Color.accent)
            }
            .font(.body)
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
            .contentShape(.rect)
        }
        .animation(.settle, value: rings)
    }
}

/// What the watch says about a change of its settings, in its words.
private struct WatchSays: ViewModifier {
    var model: SettingsModel

    func body(content: Content) -> some View {
        let isShown = Binding<Bool>(get: { model.message != nil }, set: { if !$0 { model.message = nil } })
        var title: String = ""
        if let text: String = model.message?.title { title = text }
        return content.alert(title, isPresented: isShown, presenting: model.message) { message in
            button(message)
        } message: { message in
            words(message)
        }
    }

    private func button(_ message: SettingsMessage) -> Button<Text> {
        var name: String = "OK"
        if let text: String = message.button { name = text }
        return Button(name) {}
    }

    @ViewBuilder
    private func words(_ message: SettingsMessage) -> some View {
        if let text: String = message.text { Text(text) }
    }
}

private struct FindButton: View {
    var isAway: Bool
    var ringingUntil: Date?
    var act: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let rings = ringingUntil != nil
        Button(action: act) {
            HStack(spacing: 10) {
                if !rings { Image(systemName: "bell").foregroundStyle(Color.accent) }
                Text(rings ? "Stop" : "Find watch").foregroundStyle(rings ? Look.shared.theme(scheme).ink(on: .sun) : .ink)
            }
            .font(.system(.body, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(rings ? Color.sun : .panel, in: .capsule)
            .overlay { if !rings { Capsule().strokeBorder(Color.edge, lineWidth: 1) } }
        }
        .buttonStyle(PressStyle()).opacity(isAway ? 0.5 : 1)
        .animation(.settle, value: rings)
        .sensoryFeedback(.impact, trigger: rings)
    }
}

private struct HomeRow: View {
    var state: HomeState
    var words: Words

    var body: some View {
        Row(symbol: Image(systemName: "house"), title: "Home Assistant", isLink: true) {
            HStack(spacing: 6) {
                if case .connected(let time) = state {
                    Text(words.time(time))
                } else if state != .notSetUp {
                    Image(systemName: "clock").foregroundStyle(Color.sun).font(.system(size: 14, weight: .semibold))
                    Text("Not connected")
                }
            }
            .foregroundStyle(Color.ink2)
        }
    }
}
