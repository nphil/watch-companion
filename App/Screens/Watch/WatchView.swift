import AppCore
import ScreenData
import SwiftUI
import WatchLink

/// The watch itself: its battery, finding it, where its data goes, its settings, and what it runs.
struct WatchView: View {
    var book: Book
    var link: LinkModel
    var home: HomeModel
    var health: HealthModel

    @State private var battery: BatteryPage?
    @State private var answer: String?
    @State private var asksToRemove = false
    @State private var path: [Page] = []

    enum Page: Hashable {
        case battery, home, health, test
        case settings(SettingsAddress, title: String)
        case choices(page: Int, row: Int)
    }

    var body: some View {
        let watch = book.watch
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 0) {
                    PageTitle(watch.name).padding(.bottom, 18)
                    BatteryHead(watch: watch, battery: battery) { path.append(.battery) }
                    FindButton(isAway: !watch.isConnected, ringingUntil: watch.ringingUntil) {
                        if watch.ringingUntil != nil { return book.stopRinging() }
                        Task { if !(await book.ring()) { answer = "Watch not connected" } }
                    }
                    .padding(.top, 22)
                    SectionTitle("Sync")
                    Card {
                        Button { path.append(.home) } label: { HomeRow(state: watch.home, words: book.words) }
                        if health.isAvailable && (book.isSample || !health.kinds.isEmpty) {
                            Button { path.append(.health) } label: { Row("heart.text.square", "Apple Health", healthTime, isLink: true) }
                        }
                    }
                    SectionTitle("Settings")
                    SettingsRows(book: book, page: book.settings.firstPage?.number ?? 0, rows: book.settings.firstRows,
                                 open: open, choose: choose, answer: $answer) {
                        SwitchRow(title: "Calendar", note: book.isCalendarRefused ? "Not allowed" : nil,
                                  isOn: Binding { book.hasCalendar } set: { book.setCalendar($0) })
                    }
                    if let software = watch.software {
                        Card { Row("info.circle", "Software", software) }.padding(.top, 30)
                    }
                    Card {
                        Button { path.append(.test) } label: { Row("checklist", "Test", "", isLink: true) }
                        if !book.isSample {
                            Button(role: .destructive) { asksToRemove = true } label: {
                                Text("Remove watch").foregroundStyle(Color.bad)
                                    .frame(maxWidth: .infinity, minHeight: 60).contentShape(.rect)
                            }
                        }
                    }
                    .padding(.top, 12)
                }
                .buttonStyle(PressStyle())
                .padding(.horizontal, 16).padding(.top, 44).padding(.bottom, 24)
            }
            .fadesUnderBar()
        .background(Color.ground)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { answer = await book.sync() ? "Up to date" : "Watch not connected" }
            .modifier(Answer(text: $answer))
            .confirmationDialog("Its data stays on this iPhone.", isPresented: $asksToRemove, titleVisibility: .visible) {
                Button("Remove watch", role: .destructive) { link.removeWatch() }
            }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .battery: if let battery { BatteryView(page: battery, percent: watch.battery, words: book.words, today: book.today) }
                case .home: HomeView(book: book, home: home)
                case .health: HealthView(book: book, health: health)
                case .test: TestView(link: link, trial: link.trial)
                case .settings(let address, let title):
                    SettingsView(book: book, address: address, title: title, open: open,
                                 choose: { path.append(.choices(page: $0, row: $1)) })
                case .choices(let page, let row): ChoicesView(book: book, page: page, row: row)
                }
            }
        }
        .alert(book.settings.message?.title ?? "", isPresented: Binding { book.settings.message != nil } set: {
            if !$0 { book.settings.message = nil }
        }, presenting: book.settings.message) { message in
            Button(message.button) {}
        } message: { message in
            Text(message.text)
        }
        .task(id: [watch.isConnected, book.settings.isLoaded]) { if watch.isConnected { book.settings.openFirst() } }
        .task { book.refreshCalendar() }
        .task(id: book.edition) {
            battery = await book.read { try $0.battery() } ?? nil
            await health.refresh()
        }
        .task { await showAsked() }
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
        let system = Page.settings(SettingsAddress(page: SampleSettings.system), title: "System")
        switch Show.asked.page {
        case "settings", "wheel": path = [system]
        case "choices": path = [system, .choices(page: SampleSettings.system, row: SampleSettings.longChoice)]
        case "home": path = [.home]
        case "health": path = [.health]
        case "test": path = [.test]
        case "battery":
            while battery == nil { try? await Task.sleep(for: .milliseconds(50)) }
            path = [.battery]
        default: break
        }
    }
}

/// The percentage in its ring, and beside it how long that lasts once the app knows.
private struct BatteryHead: View {
    var watch: Book.Watch
    var battery: BatteryPage?
    var open: () -> Void

    var body: some View {
        let fact = watch.isSyncing ? "Syncing" : watch.isConnecting ? "Connecting" : watch.isConnected ? nil : "Not connected"
        if let battery {
            Button(action: open) {
                HStack(spacing: 24) {
                    ring
                    VStack(alignment: .leading, spacing: 4) {
                        Text(battery.daysLeft == 1 ? "1 day left" : "\(battery.daysLeft) days left")
                            .font(.head(29, like: .title)).foregroundStyle(Color.ink).titleSize()
                        if let fact { Text(fact).foregroundStyle(Color.ink2) }
                    }
                    Spacer(minLength: 0)
                    Chevron().padding(.trailing, 16)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
        } else {
            VStack(spacing: 12) {
                ring
                if let fact { Text(fact).foregroundStyle(Color.ink2) }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var ring: some View {
        if let percent = watch.battery {
            ZStack {
                Circle().stroke(Color.raised, lineWidth: 12)
                Circle().trim(from: 0, to: Double(percent) / 100)
                    .stroke(Color.energy, style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(-90))
                Text("\(percent)%").font(.figure(24, .semibold)).foregroundStyle(Color.ink)
            }
            .frame(width: 84, height: 84).padding(10)
            .accessibilityElement(children: .ignore).accessibilityLabel("Battery").accessibilityValue("\(percent)%")
        }
    }
}

private struct FindButton: View {
    var isAway: Bool
    var ringingUntil: Date?
    var act: () -> Void

    var body: some View {
        let rings = ringingUntil != nil
        Button(action: act) {
            HStack(spacing: 10) {
                if !rings { Image(systemName: "bell").foregroundStyle(Color.accent) }
                Text(rings ? "Stop" : "Find watch").foregroundStyle(rings ? Color(0xFFFFFF, 0x17131F) : .ink)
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
