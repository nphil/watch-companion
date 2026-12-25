import SwiftUI
import UniformTypeIdentifiers

/// How far back the iPhone's data reaches, and bringing more in from the maker's export.
struct HistoryView: View {
    var book: Book
    var history: HistoryModel
    @State private var isPicking = false

    var body: some View {
        let summary: HistoryModel.Summary = history.shown(book)
        let support: HistorySupport? = book.isSample ? WatchKind.all.lazy.compactMap(\.history).first : LinkModel.shared.kind.history
        ScrollView {
            VStack(spacing: 12) {
                if summary.first != nil { held(summary) }
                if let support {
                    button
                    request(support)
                }
                if summary.first != nil { exportCard }
            }
            .buttonStyle(PressStyle())
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle("History").navigationBarTitleDisplayMode(.inline)
        .modifier(Answer(text: Binding { history.answer } set: { history.answer = $0 }))
        .fileImporter(isPresented: $isPicking, allowedContentTypes: Self.types(support)) { result in
            if case .success(let url) = result { history.add(url) }
        }
        .sheet(item: Binding { history.archive } set: { history.archive = $0 }) { archive in
            ShareSheet(url: archive.url) { history.drop(archive.url) }
        }
        .task(id: book.edition) { await history.refresh() }
        .settles("history")
    }

    private static func types(_ support: HistorySupport?) -> [UTType] {
        var types: [UTType] = [.zip]
        if let suffix: String = support?.suffix, let type = UTType(filenameExtension: suffix) { types.append(type) }
        return types
    }

    private func held(_ summary: HistoryModel.Summary) -> some View {
        Card {
            if let first: Int = summary.first { Row("calendar", "First day", day(first)) }
            Row("figure.run", "Activities", number(summary.activities))
            Row("moon", "Nights", number(summary.nights))
            Row("sun.max", "Days", number(summary.days))
        }
    }

    private var button: some View {
        GetButton(phase: phase, get: pick, stop: history.stop)
    }

    private var phase: GetPhase {
        // For the pictures: an import under way, `history.40`.
        if book.isSample, let share: Double = Show.asked.page == "history" ? Show.asked.value : nil {
            return .moving(share / 100)
        }
        if let share: Double = history.importing { return .moving(share) }
        if let words: String = history.failure { return .failed(words) }
        return .ask("Import")
    }

    private func pick() {
        if !book.isSample { isPicking = true }
    }

    private func request(_ support: HistorySupport) -> some View {
        Card {
            Link(destination: support.page) { Row("arrow.up.right.square", support.link, "", isLink: true) }
        }
    }

    private var exportCard: some View {
        Card {
            Button { if !book.isSample { history.export() } } label: {
                Row("square.and.arrow.up", "Export", exportValue, isLink: false)
            }
            .disabled(history.exporting != nil)
        }
    }

    private var exportValue: String {
        guard let share: Double = history.exporting else { return "" }
        return "\(Int((share * 100).rounded()))%"
    }

    private func day(_ day: Int) -> String {
        let style = Date.FormatStyle(locale: book.words.locale, timeZone: .gmt).month(.abbreviated).day().year()
        return Date(timeIntervalSince1970: Double(day) * 86400).formatted(style)
    }

    private func number(_ count: Int) -> String {
        book.words.number(Double(count))
    }
}

/// The system's share sheet; `done` once it has closed.
private struct ShareSheet: UIViewControllerRepresentable {
    var url: URL
    var done: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, _, _, _ in done() }
        return sheet
    }

    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
}
