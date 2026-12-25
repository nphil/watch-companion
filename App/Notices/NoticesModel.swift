import AppCore
import Diagnostics
import Foundation
import Observation
import UIKit
import WatchLink

/// What the notifications need of the watch.
@MainActor
protocol NoticeLink: AnyObject {
    /// Puts a notice of the app's own on the watch. False when no watch is there.
    func show(_ notice: WatchNotice) async -> Bool
    /// Tells the watch whether the app has notices for it.
    func offerNotices(_ isOn: Bool) async -> Bool
    /// Whether the watch shows what iOS sends it for apps. Nil when it cannot be asked.
    func showsAppNotices() async -> Bool?
    /// False when the watch did not take the change.
    func setAppNotices(_ isOn: Bool) async -> Bool
}

/// The notifications of the iPhone's apps on the watch: all of them as iOS sends them, none, or those that matter. For the
/// last the person's automation in Shortcuts hands each one to `take`, and only what gets through the `board` goes on.
/// Calls and texts are not among them: the watch gets those from iOS, by switches of its own.
@MainActor
@Observable
final class NoticesModel {
    enum Mode: String, Codable, CaseIterable, Sendable { case all, chosen, none }

    private struct Saved: Codable {
        var mode = Mode.all
        /// The watch's switch is not yet where the mode wants it.
        var isPending = false
        var lastHeard: Date?
        var board = NoticeBoard()
    }

    /// What the ready-made shortcut is called, also in Shortcuts.
    static let shortcut = "Watch notifications"

    private var saved: Saved
    @ObservationIgnored weak var link: (any NoticeLink)?
    @ObservationIgnored private let judge = NoticeJudge()
    @ObservationIgnored private let file: URL?
    /// Never a word of a notification, nor its app.
    @ObservationIgnored private let note: (String, LogLevel) -> Void
    @ObservationIgnored private var isSettling = false

    var mode: Mode { saved.mode }
    var isPending: Bool { saved.isPending }
    var board: NoticeBoard { saved.board }
    /// The automation has handed something over at least once.
    var isSetUp: Bool { saved.lastHeard != nil }
    var hasModel: Bool { judge.hasModel }

    /// Nil for `file`: nothing is kept.
    init(file: URL?, note: @escaping (String, LogLevel) -> Void) {
        (self.file, self.note) = (file, note)
        saved = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    /// Made-up ones, for looking around.
    convenience init(mode: Mode, board: NoticeBoard, isSetUp: Bool) {
        self.init(file: nil) { _, _ in }
        saved = Saved(mode: mode, lastHeard: isSetUp ? .now : nil, board: board)
    }

    // MARK: The person's rules

    func set(_ mode: Mode) {
        guard mode != self.mode else { return }
        (saved.mode, saved.isPending) = (mode, link != nil)
        save()
        Task { await settle() }
    }

    func set(_ kind: NoticeKind, passes: Bool) { change { $0.set(kind, passes: passes) } }
    func set(_ rule: NoticeBoard.AppRule, for app: String) { change { $0.set(rule, for: app) } }
    func set(waitsWhileInUse: Bool) { change { $0.waitsWhileInUse = waitsWhileInUse } }
    func correct(_ id: UInt32, to kind: NoticeKind) { change { $0.correct(id, to: kind) } }

    private func change(_ change: (inout NoticeBoard) -> Void) {
        change(&saved.board)
        save()
    }

    // MARK: The watch's switch

    /// Brings the watch's own switch in line with the choice made here. With no change waiting it is the other way round:
    /// somebody may have moved the switch on the watch.
    func settle() async {
        guard let link, !isSettling else { return }
        isSettling = true
        defer { isSettling = false }
        repeat {
            let mode = mode
            guard let isOn = await link.showsAppNotices() else { return }
            guard isPending else {
                if isOn != (mode == .all) {
                    note("Notices: the watch's switch for apps is \(isOn ? "on" : "off")", .normal)
                    saved.mode = isOn ? .all : .none
                    save()
                }
                return
            }
            if isOn != (mode == .all) {
                guard await link.setAppNotices(mode == .all) else {
                    return note("Notices: the watch did not take the change", .problem)
                }
            }
            _ = await link.offerNotices(mode == .chosen)
            if mode == self.mode {
                saved.isPending = false
                save()
                note("Notices: \(mode.rawValue)", .normal)
            }
        } while isPending
    }

    // MARK: What the automation hands over

    func take(_ notice: PhoneNotice) async {
        guard !notice.isEmpty, notice.app != Bundle.main.bundleIdentifier else { return }
        if !isSetUp { note("Notices: the first one from Shortcuts", .normal) }
        saved.lastHeard = .now
        guard mode == .chosen else { return save() }  // the watch has it from iOS, or shall have none
        let start = ContinuousClock.now
        let finding = board.needsKind(notice) ? await judge.kind(of: notice, board.corrections) : nil
        let entry = saved.board.take(notice, kind: finding?.kind, isInUse: UIApplication.shared.isProtectedDataAvailable, now: .now)
        save()
        let sorted = start.duration(to: .now)
        if entry.verdict == .shown, await link?.show(WatchNotice(entry)) != true {
            saved.board.missed(entry.id)
            save()
        }
        let time = Int(sorted / .milliseconds(1)), kind = finding?.kind?.rawValue ?? "unsorted"
        note("Notices: \(kind) (\(finding?.way ?? "app rule"), \(time) ms), \(entry.verdict.rawValue)", .normal)
    }

    /// A message of the app's own that iOS shows on this iPhone. With the watch's switch for apps on it gets there by itself.
    func tell(title: String, _ text: String) async {
        guard mode != .all, let link else { return }
        let id = UInt32(clamping: Int(Date.now.timeIntervalSince1970))
        let source = Bundle.main.bundleIdentifier ?? "app"
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? title
        let notice = WatchNotice(id: id, kind: .text, source: source, sourceName: name, title: title, text: text, time: .now)
        _ = await link.show(notice)
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(saved) else { return }
        try? data.write(to: file, options: .atomic)
    }
}

private extension WatchNotice {
    /// As a text: the watch's switch for apps is off, so that iOS's own stay away.
    init(_ entry: NoticeBoard.Entry) {
        let notice = entry.notice
        self.init(id: entry.id, kind: .text, source: notice.app.isEmpty ? "app" : notice.app, sourceName: notice.source,
                  title: notice.title.isEmpty ? notice.source : notice.title, subtitle: notice.subtitle, text: notice.text,
                  time: notice.time)
    }
}
