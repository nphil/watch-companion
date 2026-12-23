import SwiftUI
import UserNotifications
import WatchStore

/// What has to work on a real watch, the numbers to hold against it, and what to send when something does not.
struct TestView: View {
    @Bindable var link: LinkModel
    let trial: Trial
    @State private var readings: Readings?
    @State private var files: [URL] = []
    /// For a picture of a running interview.
    private let asked = Show.asked.page == "test" ? Show.asked.value.map { (done: Int($0), of: 80) } : nil

    var body: some View {
        List {
            Group {
                Checks(link: link, trial: trial)
                if let readings, readings.newest != nil { Numbers(readings: readings) }
                Section {
                    NavigationLink("Journal") { JournalView(journal: link.journal) }
                    ShareLink("Share report", items: [link.journal.file] + [link.interviewFile].compactMap(\.self) + files)
                    if link.phase == .ready || asked != nil { InterviewRow(link: link, progress: asked ?? link.interviewed) }
                    Button("Reconnect") { link.reconnect() }
                    Toggle("Notifications through this app", isOn: $link.offersNotifications)
                    Button("Start over", role: .destructive) { trial.startOver() }
                }
                Section { NavigationLink("Licences") { LicencesView() } }
            }
            .listRowBackground(Color.panel)
        }
        .scrollContentBackground(.hidden).background(Color.ground)
        .task(id: link.dataVersion) {
            readings = await link.read { try Readings($0) }
            files = await link.read { try $0.fileURLs() } ?? []
        }
        .animation(.snappy, value: trial.passed)
        .navigationTitle("Test").navigationBarTitleDisplayMode(.inline)
    }
}

private struct InterviewRow: View {
    let link: LinkModel
    let progress: (done: Int, of: Int)?

    var body: some View {
        Button { Task { await link.interview() } } label: {
            LabeledContent {
                if let (done, all) = progress { Text("\(done) of \(all)").monospacedDigit() }
            } label: {
                Text("Ask the watch").foregroundStyle(Color.accentColor)
            }
        }
        .disabled(progress != nil)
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
