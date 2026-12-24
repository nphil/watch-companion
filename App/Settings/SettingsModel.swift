import AppCore
import Foundation
import Observation
import WatchLink

/// Who answers for the watch's settings: the link, or made-up data.
@MainActor
protocol SettingsSource: AnyObject {
    /// Nil asks for the first page.
    func ask(_ address: SettingsAddress?)
    func refresh(page: Int)
    func change(page: Int, row: Int, to change: SettingsChange)
    /// What is to be kept with the watch's data.
    func keep(_ memory: SettingsMemory)
}

/// The watch's own settings as the screens show them. A page is asked for when someone opens it, never before; only the
/// pages that hold the value of a row on the first page come with that one.
@MainActor
@Observable
final class SettingsModel {
    /// The watch's own words about a change it did not make.
    var message: SettingsMessage?
    /// A page the watch wants left.
    private(set) var leaving: Int?
    /// Pages it did not answer for.
    private(set) var failed: Set<Int> = []
    /// What is kept is read; only then is anything asked.
    private(set) var isLoaded = false

    private var pages: [Int: SettingsPage] = [:]
    /// The pages read on this connection: only their rows can be changed.
    private var live: Set<Int> = []
    private var first: Int?
    private var memory = SettingsMemory()
    private var software = ""
    private var hasAskedFirst = false
    /// The pages on screen, the newest last; empty while only the Watch page shows the first one.
    @ObservationIgnored private var onScreen: [Int] = []
    @ObservationIgnored weak var source: (any SettingsSource)?

    /// The rows of the first page: read just now, or as kept from before.
    var firstRows: [SettingsRow] { firstPage?.rows ?? [] }

    var firstPage: SettingsPage? {
        first.flatMap { page($0) } ?? memory.firstPage(software: software)
    }

    /// The first page is there as kept from before, too, until it is read.
    func page(_ number: Int) -> SettingsPage? {
        guard !memory.avoids(number, software: software) else { return nil }
        if let page = pages[number] { return memory.shown(page, software: software) }
        let kept = memory.firstPage(software: software)
        return kept?.number == number ? kept : nil
    }

    func isLive(_ page: Int) -> Bool { live.contains(page) }

    // MARK: What the screens do

    /// The Watch page is open and the watch is there: the first page, once a connection.
    func openFirst() {
        guard isLoaded, !hasAskedFirst, memory.asksFirstPage(software: software) else { return }
        hasAskedFirst = true
        source?.ask(nil)
    }

    func open(_ address: SettingsAddress) {
        guard isLoaded, !memory.avoids(address.page, software: software) else { return }
        failed.remove(address.page)
        source?.ask(address)
    }

    /// Pages asked for only to be in the report, and how many of them are through.
    private(set) var forReport: [Int] = []
    var readForReport: Int { forReport.count { live.contains($0) || failed.contains($0) } }
    var isReadingForReport: Bool { readForReport < forReport.count }

    func readForReport(_ pages: [Int]) {
        forReport = pages.filter { !memory.avoids($0, software: software) }
        live.subtract(forReport)
        for page in forReport { open(SettingsAddress(page: page)) }
    }

    func appeared(_ page: Int) {
        onScreen.append(page)
    }

    func disappeared(_ page: Int) {
        if let i = onScreen.lastIndex(of: page) { onScreen.remove(at: i) }
        if leaving == page && !onScreen.contains(page) { leaving = nil }
    }

    /// Shows the change at once; the watch's answer may take it back.
    func change(page: Int, row: Int, to change: SettingsChange) {
        guard live.contains(page), let now = pages[page] else { return }
        pages[page] = now.applying(change, to: row)
        source?.change(page: page, row: row, to: change)
    }

    // MARK: What happens

    /// The watch's data is open: what was kept of its settings, and the software it runs.
    func load(_ memory: SettingsMemory, software: String) {
        (self.memory, self.software, isLoaded) = (memory, software, true)
    }

    /// Another watch, or none.
    func reset() {
        disconnected()
        (pages, first, memory, software, isLoaded) = ([:], nil, SettingsMemory(), "", false)
    }

    func runs(software: String) {
        self.software = software
    }

    func disconnected() {
        live = []
        failed = []
        forReport = []
        (hasAskedFirst, message, leaving) = (false, nil, nil)
    }

    func receive(_ event: SettingsEvent) {
        switch event {
        case .page(let page, let isFirst):
            take(page, isFirst: isFirst)
        case .changed(let page, let isFirst, let message, let leaves):
            take(page, isFirst: isFirst)
            self.message = message
            if leaves { leaving = page.number }
        case .unavailable(let address):
            if let address { failed.insert(address.page) } else { hasAskedFirst = false }
        case .valuesChanged:
            if let page = onScreen.last ?? first, live.contains(page) { source?.refresh(page: page) }
        case .lost(let page):
            memory.lost(page: page, software: software)
            pages[page] = nil
            live.remove(page)
            source?.keep(memory)
        case .answer:
            break
        }
    }

    private func take(_ read: SettingsPage, isFirst: Bool) {
        let page: SettingsPage = isFirst ? read.keepingValues(of: firstPage) : read
        pages[page.number] = page
        live.insert(page.number)
        failed.remove(page.number)
        if isFirst { first = page.number }
        let known = memory
        memory.keep(page, isFirst: isFirst, software: software)
        if !isFirst, let first, let told = pages[first]?.taking(summaryOf: page) {
            pages[first] = told
            memory.keep(told, isFirst: true, software: software)
        }
        if memory != known { source?.keep(memory) }
        if isFirst {
            for address in page.rows.compactMap(\.valuePage) { open(address) }
        }
    }
}
