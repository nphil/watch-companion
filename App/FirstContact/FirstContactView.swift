import AppCore
import SwiftUI
import UserNotifications
import WatchStore

/// The screen of the first test build: find the watch, then tick off what has to work before anything else is built.
struct FirstContactView: View {
    @Bindable var link: LinkModel
    let trial: Trial
    let home: HomeModel
    @State private var showsJournal = false
    @State private var readings: Readings?
    @State private var files: [URL] = []

    var body: some View {
        NavigationStack {
            List {
                Section { StatusRow(link: link) }
                if link.watchID == nil {
                    FindWatch(link: link)
                } else {
                    Checks(link: link, trial: trial)
                    if let readings, readings.newest != nil { Numbers(readings: readings) }
                }
                Section { HomeRow(home: home) }
            }
            .task(id: link.dataVersion) {
                readings = await link.read { try Readings($0) }
                files = await link.read { try $0.fileURLs() } ?? []
            }
            .animation(.snappy, value: trial.passed)
            .navigationTitle("Watch test")
            .navigationDestination(isPresented: $showsJournal) { JournalView(journal: link.journal) }
            .toolbar {
                if link.watchID != nil { ToolbarItem { menu } }
            }
        }
        .fontDesign(.rounded)
    }

    private var menu: some View {
        Menu("More", systemImage: "ellipsis") {
            ShareLink(items: [link.journal.file] + files) {
                Label("Share report", systemImage: "square.and.arrow.up")
            }
            Button("Reconnect", systemImage: "arrow.clockwise") { link.reconnect() }
            Toggle("Notifications through this app", systemImage: "bell", isOn: $link.offersNotifications)
            Button("Journal", systemImage: "list.bullet") { showsJournal = true }
            Divider()
            Button("Start over", systemImage: "arrow.counterclockwise", role: .destructive) { trial.startOver() }
        }
    }
}

private struct StatusRow: View {
    let link: LinkModel

    var body: some View {
        HStack(spacing: 16) {
            Image(link.kind.entries[0].picture)
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
                .opacity(link.phase == .ready ? 1 : 0.45)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(link.name ?? "Your watch")
                    .font(.headline)
                Text(status)
                    .foregroundStyle(link.phase == .ready ? Color.green : Color.secondary)
                    .contentTransition(.opacity)
            }
            Spacer()
            if let battery = link.battery {
                Text(battery, format: .percent)
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .contentTransition(.numericText(value: Double(battery)))
                    .accessibilityLabel("Watch battery \(battery) percent")
            }
        }
        .animation(.snappy, value: link.phase)
        .animation(.snappy, value: link.battery)
        .padding(.vertical, 6)
    }

    private var status: String {
        if link.watchID == nil { return "Not connected" }
        if let fetching = link.fetching { return "Syncing \(min(fetching.done + 1, fetching.of)) of \(fetching.of)" }
        return switch link.phase {
        case .ready: "Connected"
        case .opening, .introducing: "Connecting"
        case .connecting: "Searching"
        case .radioOff: "Bluetooth is off"
        case .idle: "Paused"
        }
    }
}

private struct FindWatch: View {
    let link: LinkModel
    @State private var isPairingNew = false

    var body: some View {
        Section {
            Button {
                link.choose(.existingPairing)
            } label: {
                Text(link.isPicking ? "Searching" : "Find my watch")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        } header: {
            Text("First turn off Bluetooth for \(link.kind.otherApp) in Settings.")
                .textCase(nil)
        } footer: {
            if let problem = link.problem { Text(problem).foregroundStyle(.red) }
        }
        .disabled(link.isPicking)
        Section {
            Button("Pair as new") { isPairingNew = true }
                .disabled(link.isPicking)
                .alert("Pair as new", isPresented: $isPairingNew) {
                    Button("Continue") { link.choose(.newPairing) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(link.kind.pairingHint)
                }
        }
    }
}

private struct Checks: View {
    let link: LinkModel
    let trial: Trial

    var body: some View {
        Section {
            ForEach(Trial.Check.allCases) { check in
                let isPassed = trial.passed[check] != nil
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(check.title).foregroundStyle(isPassed ? Color.secondary : Color.primary)
                    } icon: {
                        Image(systemName: isPassed ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isPassed ? Color.green : Color.secondary)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    if check == trial.next {
                        if let action = check.action {
                            Text(action).font(.callout).foregroundStyle(.secondary)
                        }
                        if check == .notification { NotificationTest(link: link, trial: trial) }
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: check == .notification ? .contain : .combine)
                .accessibilityValue(isPassed ? "Done" : "To do")
            }
        }
    }
}

private extension Trial.Check {
    var title: String {
        switch self {
        case .connect: "Connect"
        case .battery: "Battery"
        case .files: "Sync"
        case .notification: "Notifications"
        case .range: "Out of range"
        case .airplane: "Airplane mode"
        case .restart: "iPhone restart"
        }
    }

    /// What the person has to do; nil when it happens by itself.
    var action: String? {
        switch self {
        case .connect, .battery, .files, .notification: nil
        case .range: "Walk away from the iPhone, then come back."
        case .airplane: "On for 10 seconds, with Bluetooth off too."
        case .restart: "Restart, wait a minute, then open this app."
        }
    }
}

/// Numbers to hold against the watch.
private struct Numbers: View {
    let readings: Readings

    var body: some View {
        Section {
            row("Steps", readings.steps)
            row("Heart rate", readings.heartRate)
            row("Resting heart rate", readings.restingHeartRate)
            row("Stress", readings.stress)
            row("Energy", readings.bodyBattery)
            if let minutes = readings.sleepMinutes {
                LabeledContent("Sleep") {
                    Text(Duration.seconds(minutes * 60), format: .units(allowed: [.hours, .minutes], width: .narrow))
                }
            }
        } header: {
            if let newest = readings.newest { Text(newest, format: .dateTime.weekday().hour().minute()) }
        }
        .monospacedDigit()
    }

    @ViewBuilder
    private func row(_ title: LocalizedStringKey, _ value: Int?) -> some View {
        if let value { LabeledContent(title) { Text(value, format: .number) } }
    }
}

private struct HomeRow: View {
    let home: HomeModel

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Home Assistant")
                status
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            PasteButton(payloadType: String.self) { texts in
                Task { @MainActor in
                    if let text = texts.first { home.pair(text) }
                }
            }
            .labelStyle(.iconOnly)
        }
        .swipeActions {
            if home.state != .notSetUp {
                Button("Forget", role: .destructive) { home.forget() }
            }
        }
    }

    private var status: Text {
        if let problem = home.pairingProblem { return Text(problem) }
        return switch home.state {
        case .notSetUp: Text("Not set up")
        case .waiting: Text("Waiting")
        case .connected(let time): Text("Connected \(time, format: .dateTime.hour().minute())")
        case .unreachable(let time): Text("Unreachable since \(time, format: .dateTime.hour().minute())")
        case .needsAttention(.pairAgain): Text("Pair again")
        case .needsAttention(.confirmInHomeAssistant): Text("Press Submit there")
        case .needsAttention(.update): Text("Update needed")
        case .needsAttention(.wrongWatch): Text("Other watch paired")
        case .needsAttention(.phoneClock): Text("Check iPhone clock")
        case .needsAttention(.appFault): Text("App error")
        }
    }
}

private struct NotificationTest: View {
    let link: LinkModel
    let trial: Trial
    @State private var wasSent = false
    @State private var isBlocked = false

    var body: some View {
        if wasSent {
            Text("Lock the iPhone. Did it reach the watch?").font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Yes") { trial.pass(.notification) }
                    .buttonStyle(.borderedProminent)
                Button("No") {
                    // Has iOS ask whether the watch may show notifications, then it can be tried again.
                    if link.sharesNotifications == false { link.askToShareNotifications() }
                    withAnimation { wasSent = false }
                }
                .buttonStyle(.bordered)
            }
        } else {
            Button("Send a test") { Task { await send() } }
                .buttonStyle(.borderedProminent)
                .alert("Notifications are off", isPresented: $isBlocked) {
                    Button("Settings") {
                        if let settings = URL(string: UIApplication.openNotificationSettingsURLString) {
                            UIApplication.shared.open(settings)
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                }
        }
    }

    private func send() async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            isBlocked = true
            return
        }
        let content = UNMutableNotificationContent()
        content.title = "Hello, watch"
        content.body = "This is a test."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "test", content: content, trigger: trigger))
        link.journal.note("Test notification in 10 s, shared by iOS: \(link.sharesNotifications.map { $0 ? "yes" : "no" } ?? "unknown")")
        withAnimation { wasSent = true }
    }
}

private struct JournalView: View {
    let journal: Journal

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(Array(journal.lines.enumerated().reversed()), id: \.offset) { _, line in
                    Text(line).font(.caption2.monospaced()).textSelection(.enabled)
                }
            }
            .padding()
        }
        .navigationTitle("Journal")
        .navigationBarTitleDisplayMode(.inline)
    }
}
