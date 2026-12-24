import Diagnostics
import SwiftUI

/// Where the journal goes while the app runs: the server, what gets through, and whether it does.
struct LogsView: View {
    let logs: Logs
    @State private var server = ""
    @State private var topic = ""
    @State private var token = ""
    @FocusState private var typing: Field?

    private enum Field { case server, topic, token }

    var body: some View {
        List {
            Group {
                address
                sending
                Section {
                    Button("Reset") {
                        typing = nil
                        logs.reset()
                        load()
                    }
                }
            }
            .listRowBackground(Color.panel)
        }
        .scrollContentBackground(.hidden).background(Color.ground)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Logs").navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onDisappear(perform: keep)
        .onChange(of: typing) { keep() }
        .onSubmit(keep)
        .settles("logs")
    }

    private var address: some View {
        Section {
            LabeledContent("Server") {
                TextField("https://ntfy.example.org", text: $server)
                    .keyboardType(.URL).focused($typing, equals: .server)
            }
            LabeledContent("Topic") {
                TextField("phone-logs", text: $topic).focused($typing, equals: .topic)
            }
            LabeledContent("Token") {
                SecureField("None", text: $token).focused($typing, equals: .token)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .multilineTextAlignment(.trailing)
    }

    private var sending: some View {
        let isUsable: Bool = (try? NtfyConfig.parse(server: server, topic: topic, token: token).get()) != nil
        let isOn = Binding<Bool>(get: { logs.isOn }, set: { keep(); logs.turn(on: $0) })
        let isDetailed = Binding<Bool>(get: { logs.isDetailed }, set: { logs.turnDetail(on: $0) })
        return Section {
            Toggle("Send logs", isOn: isOn).disabled(!isUsable && !logs.isOn)
            Toggle("Detailed", isOn: isDetailed)
            LogStatus(logs: logs)
            Button("Send test") {
                keep()
                Task { await logs.test() }
            }
            .disabled(!isUsable || logs.isTesting)
        }
    }

    private func load() {
        (server, topic, token) = (logs.server, logs.topic, logs.token)
    }

    private func keep() {
        logs.set(server: server, topic: topic, token: token)
    }
}

/// One line: what became of the last try, or why there is none.
private struct LogStatus: View {
    let logs: Logs

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            LabeledContent("Status") { Text(words(at: time.date)).monospacedDigit() }
        }
    }

    private func words(at now: Date) -> String {
        if logs.config == nil { return problem }
        if logs.isTesting { return "Sending" }
        switch logs.state {
        case .ready: return logs.isOn ? "Ready" : "Off"
        case .sent(let time):
            let ago = Duration.seconds(max(0, Int(now.timeIntervalSince(time))))
            return "Sent \(ago.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 1))) ago"
        case .waits: return "Waits for the server"
        case .needsToken: return "Refused: needs a token"
        case .refused: return "Refused"
        case .serverSaid(let status): return "Server said \(status)"
        }
    }

    private var problem: String {
        guard !logs.server.isEmpty || !logs.topic.isEmpty else { return "Not set up" }
        guard case .failure(let problem) = NtfyConfig.parse(server: logs.server, topic: logs.topic, token: logs.token)
        else { return "Not set up" }
        return switch problem {
        case .server: "Not a server address"
        case .plaintext: "Needs https"
        case .topic: "Topic: letters, digits, - and _"
        case .token: "Token has spaces"
        }
    }
}

/// "Send report": the journal and the watch's files to the log server, with how far it is.
struct SendReportRow: View {
    let logs: Logs
    let isReady: @MainActor () -> Bool
    let contents: @MainActor () -> ReportContents

    var body: some View {
        Button { Task { await logs.sendReport(when: isReady, contents) } } label: {
            LabeledContent {
                if let words { Text(words).monospacedDigit() }
            } label: {
                ActionTitle(title: "Send report")
            }
        }
        .disabled(isBusy)
    }

    private var isBusy: Bool {
        switch logs.report {
        case .waiting, .packing, .sending: true
        default: false
        }
    }

    private var words: String? {
        switch logs.report {
        case nil: nil
        case .waiting: "Reading settings"
        case .packing: "Packing"
        case .sending(let number, let count): "\(number) of \(count)"
        case .sent: "Sent"
        case .failed(.waits): "Server not reached"
        case .failed(.needsToken), .failed(.refused): "Refused"
        case .failed(.serverSaid(413)): "Too large"
        case .failed(.serverSaid(let status)): "Server said \(status)"
        case .failed(.ready), .failed(.sent): "Could not pack"
        }
    }
}
