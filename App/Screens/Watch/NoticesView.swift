import AppCore
import SwiftUI
import WatchLink

/// Which of the iPhone's notifications the watch gets: all, none, or by kind and by app.
struct NoticesView: View {
    var book: Book
    var open: (WatchView.Page) -> Void

    @Environment(\.openURL) private var openURL
    private var notices: NoticesModel { book.notices }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                modes
                if notices.isPending { waiting }
                if notices.mode == .chosen { chosen }
                direct
            }
            .buttonStyle(PressStyle())
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
            .animation(.settle, value: notices.mode)
            .animation(.settle, value: notices.isSetUp)
            .animation(.settle, value: notices.isPending)
        }
        .fadesUnderBar()
        .background { Ground() }
        .modifier(Answer(text: Binding { notices.problem } set: { notices.problem = $0 }))
        .navigationTitle("iPhone notifications").navigationBarTitleDisplayMode(.inline)
        // Goes on when the page is left: half an answer is not a no.
        .onChange(of: book.watch.isConnected, initial: true) { if !book.isSample { Task { await notices.settle() } } }
        .settles("notifications", "notificationsnew")
    }

    private var modes: some View {
        Picker("Shown on the watch", selection: Binding { notices.mode } set: { notices.set($0) }) {
            ForEach(notices.modes, id: \.self) { mode in Text(mode.title).tag(mode) }
        }
        .pickerStyle(.segmented)
    }

    /// The watch has to say yes; while it is away, when it is back.
    private var waiting: some View {
        HStack(spacing: 8) {
            if book.watch.isConnected { ProgressView() }
            Text("Waiting for watch").font(.subheadline).foregroundStyle(Color.ink2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 12)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var chosen: some View {
        if notices.isSetUp {
            today
        } else {
            NoticeSetup().padding(.top, 20)
        }
        if !notices.hasModel && !book.isSample {
            Card { Row("sparkles", "Apple Intelligence", "Off") }.padding(.top, 12)
        }
        SectionTitle("Gets through")
        Card {
            ForEach(NoticeKind.allCases, id: \.self) { kind in
                SwitchRow(symbol: kind.symbol, title: kind.title,
                          isOn: Binding { notices.board.kinds.contains(kind) } set: { notices.set(kind, passes: $0) })
            }
        }
        SectionTitle("When")
        Card {
            SwitchRow(symbol: "iphone", title: "While iPhone is in use",
                      isOn: Binding { !notices.board.waitsWhileInUse } set: { notices.set(waitsWhileInUse: !$0) })
        }
        if notices.isSetUp { apps }
    }

    private var today: some View {
        let count = notices.board.today(book.date)
        return Card {
            Button { open(.noticeLog) } label: {
                Row(symbol: Image(systemName: "tray.full"), title: "Today", isLink: true) {
                    Text("\(count.shown) shown, \(count.held) held back").monospacedDigit().foregroundStyle(Color.ink2)
                }
            }
        }
        .padding(.top, 20)
    }

    @ViewBuilder
    private var apps: some View {
        SectionTitle("Apps")
        Card(inset: 16) {
            ForEach(notices.board.apps) { app in AppRuleRow(notices: notices, app: app) }
            Button { if let shortcuts { openURL(shortcuts) } } label: {
                HStack(spacing: 8) {
                    Text("Choose apps").foregroundStyle(Color.accent)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.forward").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink3)
                }
                .font(.body).padding(.horizontal, 16).frame(minHeight: 60).contentShape(.rect)
            }
            .accessibilityHint("Opens Shortcuts")
        }
    }

    /// The shortcut, where the apps are picked.
    private var shortcuts: URL? {
        URL(string: "shortcuts://open-shortcut")?.appending(queryItems: [URLQueryItem(name: "name", value: NoticesModel.shortcut)])
    }

    /// Calls and texts come from iOS, by the watch's own switches.
    @ViewBuilder
    private var direct: some View {
        if let page = book.noticeSettings {
            SectionTitle("On the watch")
            Card {
                Button { open(.settings(SettingsAddress(page: page), title: "Calls and texts")) } label: {
                    Row("phone", "Calls and texts", "", isLink: true)
                }
            }
        }
    }
}

/// Hands the ready-made shortcut to Shortcuts, and says what to do there. Gone once the first notification came through.
private struct NoticeSetup: View {
    var body: some View {
        Card {
            if let file = Bundle.main.url(forResource: NoticesModel.shortcut, withExtension: "shortcut") {
                ShareLink(item: file) {
                    Row(symbol: Image(systemName: "1.circle.fill"), title: "Add to Shortcuts") {
                        Image(systemName: "square.and.arrow.up").foregroundStyle(Color.accent)
                    }
                }
            }
            step(2, "Pick apps")
            step(3, "Turn on Automation")
            HStack(spacing: 14) {
                ProgressView().frame(width: 24)
                Text("Waiting for a notification").foregroundStyle(Color.ink2)
                Spacer(minLength: 0)
            }
            .font(.body).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
            .accessibilityElement(children: .combine)
        }
    }

    private func step(_ number: Int, _ title: String) -> some View {
        Row("\(number).circle", title, "")
    }
}

/// An app and its own rule.
private struct AppRuleRow: View {
    var notices: NoticesModel
    var app: NoticeBoard.App

    var body: some View {
        let rule: NoticeBoard.AppRule = notices.board.rule(for: app.id)
        Menu {
            Picker(app.name, selection: Binding { rule } set: { notices.set($0, for: app.id) }) {
                ForEach(NoticeBoard.AppRule.allCases, id: \.self) { rule in Text(rule.title).tag(rule) }
            }
        } label: {
            HStack(spacing: 12) {
                Text(app.name).foregroundStyle(Color.ink).lineLimit(1)
                Spacer(minLength: 0)
                Text(rule.title).foregroundStyle(rule == .byKind ? Color.ink2 : Color.ink)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink3)
            }
            .font(.body).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60).contentShape(.rect)
        }
        .accessibilityLabel(app.name).accessibilityValue(rule.title)
    }
}

/// What came in the last two days, what became of it, and a tap to put it right.
struct NoticeLogView: View {
    var book: Book
    @State private var shows = Part.all
    @State private var answer: String?

    enum Part: String, CaseIterable { case all = "All", shown = "Shown", held = "Held back" }

    var body: some View {
        let days: [Day] = days
        ScrollView {
            LazyVStack(spacing: 0) {
                Picker("Show", selection: $shows) {
                    ForEach(Part.allCases, id: \.self) { part in Text(part.rawValue).tag(part) }
                }
                .pickerStyle(.segmented)
                if days.isEmpty { Text("None").foregroundStyle(Color.ink2).padding(.top, 60) }
                ForEach(days) { day in
                    SectionTitle(day.title)
                    Card {
                        ForEach(day.entries) { entry in NoticeRow(book: book, entry: entry, answer: $answer) }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .fadesUnderBar()
        .background { Ground() }
        .modifier(Answer(text: $answer))
        .navigationTitle("Notifications").navigationBarTitleDisplayMode(.inline)
        .settles("noticelog")
    }

    private struct Day: Identifiable {
        var id: Date
        var title: String
        var entries: [NoticeBoard.Entry]
    }

    private var days: [Day] {
        let entries = book.notices.board.entries.filter { shows == .all || ($0.verdict == .shown) == (shows == .shown) }
        let calendar = Calendar.current, now = book.date
        return Dictionary(grouping: entries) { calendar.startOfDay(for: $0.notice.time) }
            .sorted { $0.key > $1.key }
            .map { day, entries in
                let ago = calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: now)).day ?? 0
                let title = ago <= 0 ? "Today" : ago == 1 ? "Yesterday" : day.formatted(.dateTime.weekday(.wide))
                return Day(id: day, title: title, entries: entries)
            }
    }
}

/// One notification. Its menu says what it is, or gives its app a rule.
private struct NoticeRow: View {
    var book: Book
    var entry: NoticeBoard.Entry
    @Binding var answer: String?

    private var notices: NoticesModel { book.notices }

    var body: some View {
        Menu {
            Picker("What it is", selection: Binding { entry.kind } set: { correct(to: $0) }) {
                ForEach(NoticeKind.allCases, id: \.self) { kind in
                    Label(kind.title, systemImage: kind.symbol).tag(NoticeKind?.some(kind))
                }
            }
            if !entry.notice.app.isEmpty {
                Section(entry.notice.source) {
                    Button("Always show", systemImage: "checkmark.circle") { rule(.always) }
                    Button("Never show", systemImage: "nosign") { rule(.never) }
                }
            }
        } label: {
            line
        }
        .menuOrder(.fixed)
        .accessibilityElement(children: .combine)
        .accessibilityValue(entry.outcome)
    }

    private var line: some View {
        let notice = entry.notice, isShown = entry.verdict == .shown
        return HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: entry.kind?.symbol ?? "questionmark").font(.system(size: 18))
                .foregroundStyle(isShown ? Color.accent : Color.ink3).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(notice.source).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(book.words.time(notice.time)).monospacedDigit().layoutPriority(1)
                }
                .font(.subheadline).foregroundStyle(Color.ink2)
                Text(notice.title.isEmpty ? notice.text : notice.title).font(.body.weight(.medium))
                    .foregroundStyle(Color.ink).lineLimit(1)
                if !notice.title.isEmpty, !notice.text.isEmpty {
                    Text(notice.text).font(.subheadline).foregroundStyle(Color.ink2).lineLimit(2)
                }
                if !isShown { Text(entry.outcome).font(.footnote.weight(.medium)).foregroundStyle(Color.ink3).padding(.top, 2) }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60).contentShape(.rect)
    }

    private func correct(to kind: NoticeKind?) {
        guard let kind, kind != entry.kind else { return }
        notices.correct(entry.id, to: kind)
        answer = notices.board.kinds.contains(kind) ? "Such ones get through" : "Such ones stay back"
    }

    private func rule(_ rule: NoticeBoard.AppRule) {
        notices.set(rule, for: entry.notice.app)
        answer = rule == .always ? "\(entry.notice.source): always" : "\(entry.notice.source): never"
    }
}

private extension NoticeBoard.Entry {
    /// Why the watch did not get it.
    var outcome: String {
        switch verdict {
        case .shown: "Shown"
        case .kindIsOff: "Held back: \(kind?.title ?? "Other")"
        case .appIsOff: "Held back: app is off"
        case .inUse: "Held back: iPhone in use"
        case .again: "Held back: repeated"
        case .missed: "Watch was away"
        }
    }
}

extension NoticesModel.Mode {
    var title: String {
        switch self {
        case .all: "All"
        case .chosen: "What matters"
        case .none: "None"
        }
    }
}

private extension NoticeBoard.AppRule {
    var title: String {
        switch self {
        case .byKind: "By kind"
        case .always: "Always"
        case .never: "Never"
        }
    }
}

extension NoticeKind {
    var title: String {
        switch self {
        case .message: "Messages"
        case .code: "Codes"
        case .alarm: "Alarms"
        case .delivery: "Deliveries"
        case .plan: "Calendar and travel"
        case .money: "Money"
        case .news: "News"
        case .social: "Social"
        case .offer: "Offers"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .message: "bubble.left"
        case .code: "key"
        case .alarm: "exclamationmark.triangle"
        case .delivery: "shippingbox"
        case .plan: "calendar"
        case .money: "creditcard"
        case .news: "newspaper"
        case .social: "heart"
        case .offer: "tag"
        case .other: "ellipsis.circle"
        }
    }
}
