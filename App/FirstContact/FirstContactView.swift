import SwiftUI
import UserNotifications
import WatchLink

/// The screen of the first test build: find the watch, then tick off what has to work before anything else is built.
struct FirstContactView: View {
    let link: LinkModel
    let trial: Trial

    var body: some View {
        NavigationStack {
            List {
                Section { StatusRow(link: link) }
                if link.watchID == nil {
                    FindWatch(link: link)
                } else {
                    Checks(link: link, trial: trial)
                    if let today = link.today, today.newest != nil { Today(today: today) }
                    Help(link: link, trial: trial)
                }
            }
            .animation(.snappy, value: trial.passed)
            .navigationTitle("First contact")
        }
        .fontDesign(.rounded)
    }
}

private struct StatusRow: View {
    let link: LinkModel

    var body: some View {
        HStack(spacing: 16) {
            Image(.pickerWatch)
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
                .opacity(link.phase == .ready ? 1 : 0.45)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(link.identity?.name ?? "Your watch")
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
        if link.watchID == nil { return "Not chosen yet" }
        if let fetching = link.fetching { return "Fetching file \(min(fetching.done + 1, fetching.of)) of \(fetching.of)" }
        return switch link.phase {
        case .ready: "Connected"
        case .opening, .introducing: "Connecting"
        case .connecting: "Looking for the watch"
        case .radioOff: "Bluetooth is off"
        case .idle: "Paused"
        }
    }
}

private struct FindWatch: View {
    let link: LinkModel

    var body: some View {
        Section {
            Step(number: 1, text: "Open Settings, then Privacy & Security, then Bluetooth. Switch **Garmin Connect** off.")
            Step(number: 2, text: "Keep the watch next to the iPhone and tap the button. It can take half a minute to show up.")
            Button {
                link.choose(.existingPairing)
            } label: {
                Text(link.isPicking ? "Looking…" : "Find my watch")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(link.isPicking)
            .listRowSeparator(.hidden)
        } footer: {
            if let problem = link.problem { Text(problem).foregroundStyle(.red) }
        }
        Section {
            Text("On the watch, hold **MENU** and choose Connectivity, Phone, Pair Phone. Then tap below.")
            Button("Pair it as new") { link.choose(.newPairing) }
                .disabled(link.isPicking)
        } header: {
            Text("Only if it does not show up")
        }
    }
}

private struct Step: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number, format: .number)
                .font(.headline.monospacedDigit())
                .foregroundStyle(.tint)
            Text(text)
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
                VStack(alignment: .leading, spacing: 10) {
                    Label {
                        Text(check.title).foregroundStyle(isPassed ? Color.secondary : Color.primary)
                    } icon: {
                        Image(systemName: isPassed ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isPassed ? Color.green : Color.secondary)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    if check == trial.next {
                        Text(check.instruction).font(.callout).foregroundStyle(.secondary)
                        if check == .notification { NotificationTest(link: link, trial: trial) }
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: check == .notification ? .contain : .combine)
                .accessibilityValue(isPassed ? "Done" : "To do")
            }
        } header: {
            Text(trial.next == nil ? "Everything works" : "\(trial.passed.count) of \(Trial.Check.allCases.count) done")
        }
    }
}

private extension Trial.Check {
    var title: String {
        switch self {
        case .connect: "Connects to the watch"
        case .battery: "Reads the battery"
        case .files: "Fetches what the watch recorded"
        case .notification: "iPhone notifications reach the watch"
        case .range: "Comes back after you walk away"
        case .airplane: "Comes back after airplane mode"
        case .restart: "Comes back after an iPhone restart"
        }
    }

    var instruction: LocalizedStringKey {
        switch self {
        case .connect, .battery: "This happens by itself. Keep the watch close."
        case .files: "This happens by itself and can take a few minutes the first time."
        case .notification: "Tap **Send a test**, lock the iPhone and look at the watch."
        case .range: "Leave the iPhone here and walk away with the watch until it shows no phone. Then come back."
        case .airplane: "Switch airplane mode on and make sure Bluetooth is off too. Wait 10 seconds and switch it off again."
        case .restart: "Restart the iPhone and unlock it. Wait one minute **before** you open this app."
        }
    }
}

/// Numbers to hold against the watch.
private struct Today: View {
    let today: TodayReading

    var body: some View {
        Section {
            row("Steps today", today.steps)
            row("Heart rate", today.heartRate)
            row("Resting heart rate", today.restingHeartRate)
            row("Stress", today.stress)
            row("Body Battery", today.bodyBattery)
            if let sleep = today.sleep {
                LabeledContent("Last sleep") {
                    Text(Duration.seconds(sleep), format: .units(allowed: [.hours, .minutes], width: .narrow))
                }
            }
        } header: {
            Text("Read from the watch")
        } footer: {
            if let newest = today.newest { Text("Up to \(newest, format: .dateTime.weekday().hour().minute())") }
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
        if isBlocked {
            Text("Allow notifications for this app in Settings first.").font(.callout).foregroundStyle(.red)
        }
        HStack {
            Button("Send a test") { Task { await send() } }
                .buttonStyle(.borderedProminent)
            if wasSent {
                Button("It arrived") { trial.pass(.notification) }
                    .buttonStyle(.bordered)
            }
        }
        if wasSent, link.sharesNotifications == false {
            Button("Nothing came") { link.askToShareNotifications() }
                .buttonStyle(.bordered)
        }
    }

    private func send() async {
        let center = UNUserNotificationCenter.current()
        isBlocked = (try? await center.requestAuthorization(options: [.alert, .sound])) != true
        guard !isBlocked else { return }
        let content = UNMutableNotificationContent()
        content.title = "Hello, watch"
        content.body = "If you read this on your wrist, notifications work."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 10, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "test", content: content, trigger: trigger))
        link.journal.note("Test notification in 10 s, shared by iOS: \(link.sharesNotifications.map { $0 ? "yes" : "no" } ?? "unknown")")
        withAnimation { wasSent = true }
    }
}

private struct Help: View {
    @Bindable var link: LinkModel
    let trial: Trial

    var body: some View {
        Section {
            ShareLink(items: [link.journal.file] + link.shelf.all) {
                Label("Send the report", systemImage: "square.and.arrow.up")
            }
            Button("Connect again", systemImage: "arrow.clockwise") { link.reconnect() }
            Toggle("Offer notifications through the app", isOn: $link.offersNotifications)
            NavigationLink("Journal") { JournalView(journal: link.journal) }
            Button("Start the checks over", systemImage: "arrow.counterclockwise") { trial.startOver() }
        } header: {
            Text("If something does not work")
        } footer: {
            Text("""
                The report holds what the watch recorded, your heart rate and sleep included, and its serial number. \
                Do not choose Forget This Device in Settings: Garmin Connect would lose the watch too.
                """)
        }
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
