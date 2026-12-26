import Observation
import SwiftUI
import UserNotifications
import WatchLink

/// Which ways lead to the watch's screen: numbered notices by each of them, one after the other. Only the person at the
/// watch can say which got through; everything else is in the journal.
@MainActor
@Observable
final class NoticeTrial {
    /// Straight from the app, sorted as an app's or as a text, or the usual way through iOS. The second three go out
    /// while the watch knows that the app has notices for it.
    static let count = 6
    private static let pause = Duration.seconds(6)

    /// The one that was sent last, while the trial runs.
    private(set) var running: Int?
    private(set) var isDone = false
    private(set) var problem: String?
    var seen: Set<Int> = []
    private(set) var isReported = false

    func run(_ link: LinkModel) async {
        (running, isDone, problem, seen, isReported) = (0, false, nil, [], false)
        defer { running = nil }
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            return problem = "Notifications are off for this app"
        }
        let passes: String = link.settings.firstRows.first { $0.valuePage != nil }?.value ?? "not read"
        let shares: String = link.sharesNotifications.map { $0 ? "yes" : "no" } ?? "unknown"
        link.journal.note("Notice trial: the watch lets through: \(passes); shared by iOS: \(shares)")
        // The watch hears what the app offers when a conversation starts, so the second half needs a new one.
        for (offers, numbers) in [(false, 1...3), (true, 4...6)] {
            guard await link.offerNotices(offers) else { return await stop(link, "Watch not connected") }
            for number in numbers {
                running = number
                guard await send(number, link) else { return await stop(link, "Watch not connected") }
                try? await Task.sleep(for: Self.pause)
            }
        }
        await stop(link, nil)
        isDone = true
    }

    private func stop(_ link: LinkModel, _ problem: String?) async {
        self.problem = problem
        if let problem { link.journal.note("Notice trial: \(problem)", .problem) }
        _ = await link.offerNotices(link.notices.mode == .chosen)
    }

    private func send(_ number: Int, _ link: LinkModel) async -> Bool {
        let title = "Test \(number)", text = "This is number \(number) of \(Self.count)."
        link.journal.note("Notice trial: number \(number)")
        guard number % 3 != 0 else {
            let content = UNMutableNotificationContent()
            (content.title, content.body, content.sound) = (title, text, .default)
            try? await UNUserNotificationCenter.current()
                .add(UNNotificationRequest(identifier: "notice-trial-\(number)", content: content, trigger: nil))
            return link.phase == .ready
        }
        return await link.send(WatchNotice(id: UInt32(Date.now.timeIntervalSince1970), kind: number % 3 == 1 ? .other : .text,
                                           source: Bundle.main.bundleIdentifier ?? "app",
                                           sourceName: Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "",
                                           title: title, text: text, time: .now))
    }

    func report(_ link: LinkModel) {
        isReported = true
        let numbers: String = seen.isEmpty ? "none" : seen.sorted().map(String.init).joined(separator: ", ")
        link.journal.note("Notice trial: seen on the watch: \(numbers)")
        link.notices.prove(!seen.isDisjoint(with: [1, 2, 4, 5]))
        if seen.contains(3) || seen.contains(6) { link.trial.pass(.notification) }
        let sent = (1...Self.count).filter { $0 % 3 == 0 }.map { "notice-trial-\($0)" }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: sent)
    }
}

struct NoticeTrialView: View {
    let link: LinkModel
    @State private var trial = NoticeTrial()

    var body: some View {
        List {
            Group {
                Section {
                    Button { Task { await trial.run(link) } } label: {
                        LabeledContent {
                            if let running = trial.running { Text("\(running) of \(NoticeTrial.count)").monospacedDigit() }
                        } label: {
                            ActionTitle(title: "Send \(NoticeTrial.count) notifications")
                        }
                    }
                    .disabled(trial.running != nil || link.phase != .ready)
                    if let problem = trial.problem { Text(problem).foregroundStyle(Color.bad) }
                    if link.sharesNotifications == false {
                        Button("Share system notifications") { link.askToShareNotifications() }
                    }
                }
                if trial.running != nil || trial.isDone { answers }
            }
            .listRowBackground(Color.panel)
        }
        .scrollContentBackground(.hidden).background { Ground() }
        .animation(.snappy, value: trial.isDone)
        .navigationTitle("Notifications").navigationBarTitleDisplayMode(.inline)
        .settles("notices")
    }

    private var answers: some View {
        Section("Seen on the watch") {
            HStack(spacing: 8) {
                ForEach(1...NoticeTrial.count, id: \.self) { number in SeenButton(number: number, seen: $trial.seen) }
            }
            .buttonStyle(.plain)
            .disabled(trial.isReported)
            Button { trial.report(link) } label: {
                LabeledContent {
                    if trial.isReported { Image(systemName: "checkmark").foregroundStyle(Color.accent) }
                } label: {
                    ActionTitle(title: "Done")
                }
            }
            .disabled(!trial.isDone || trial.isReported)
        }
    }
}

private struct SeenButton: View {
    let number: Int
    @Binding var seen: Set<Int>

    var body: some View {
        let isSeen: Bool = seen.contains(number)
        Button { if isSeen { seen.remove(number) } else { seen.insert(number) } } label: {
            Text(number, format: .number).font(.headline).monospacedDigit()
                .foregroundStyle(isSeen ? Color.accentInk : Color.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isSeen ? Color.accent : Color.raised, in: .capsule)
        }
        .accessibilityAddTraits(isSeen ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isSeen)
    }
}
