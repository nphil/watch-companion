import AppCore
import Foundation
import WatchLink

/// Made-up settings with every kind of row, for looking around and for pictures. Changes stay here.
@MainActor
final class SampleSettings: SettingsSource {
    static let system = 26
    /// The list of activities, the one to put it in order, and two activities.
    static let activities = 1, order = 146, run = 0x1_0012, bike = 0x2_0012
    /// What the watch's control menu holds, and the first of what it could.
    static let controls = 30, addable = 3
    /// The row of the system page whose choices have a page of their own, and the one that opens a wheel.
    static let longChoice = 4, duration = 8

    let model = SettingsModel()
    private var pages = Dictionary(uniqueKeysWithValues: SampleSettings.made.map { ($0.number, $0) })

    init() {
        var memory = SettingsMemory()
        memory.keep(Self.made[0], isFirst: true, software: "")
        model.source = self
        model.load(memory, software: "")
    }

    func ask(_ address: SettingsAddress?) {
        if let page = pages[address?.page ?? Self.made[0].number] {
            model.receive(.page(page, isHome: address == nil))
        }
    }

    func refresh(page: Int) {}

    func change(page: Int, row: Int, to change: SettingsChange) {
        guard change == .menu else {
            pages[page] = pages[page]?.applying(change, to: row)
            return
        }
        // The activity goes off the list, and its page is left.
        pages[Self.activities]?.rows.removeAll { $0.control == .link(SettingsAddress(page: page)) }
        if let gone = pages[page] {
            model.receive(.changed(gone, isHome: false, message: nil, leaves: true))
        }
    }

    func keep(_ memory: SettingsMemory) {}

    private static let sure = SettingsConfirmation(title: "Turn Off Tracking?", text: "The record will stop.",
                                                   yes: "Turn Off", no: "Cancel", isDestructive: true)

    private static func link(_ id: Int, _ title: String, _ page: Int, value: String? = nil) -> SettingsRow {
        SettingsRow(id: id, title: title, value: value, control: .link(SettingsAddress(page: page)))
    }

    private static func choice(_ id: Int, _ title: String, _ options: [String], _ selected: Int,
                               closes: Bool = true) -> SettingsRow {
        SettingsRow(id: id, title: title, value: options[selected],
                    control: .choice(SettingsChoices(options.map { SettingsChoice($0) }, selected: selected,
                                                     closes: closes)))
    }

    private static func activity(_ number: Int, _ name: String) -> SettingsPage {
        var page = SettingsPage(number: number, title: name, rows: [
            SettingsRow(id: 1, title: "Auto Pause", control: .toggle(isOn: false, confirmation: nil)),
            choice(2, "GPS", ["Off", "GPS Only", "All Systems"], 1),
        ])
        page.menu = [SettingsMenuItem(id: 0, title: "Remove from List", does: .act(nil))]
        return page
    }

    private static var activityList: SettingsPage {
        var page = SettingsPage(number: activities, title: "Activities & Apps", rows: [
            link(1, "Run", run), link(2, "Bike", bike),
        ])
        page.menu = [SettingsMenuItem(id: 0, title: "Edit", does: .open(SettingsAddress(page: order)))]
        return page
    }

    private static func control(_ id: Int, _ title: String, _ symbol: String,
                                isRemovable: Bool = true) -> SettingsListItem {
        SettingsListItem(id: id, title: title, isRemovable: isRemovable, symbol: symbol)
    }

    private static func offer(_ id: Int, _ title: String, _ symbol: String) -> SettingsRow {
        SettingsRow(id: id, title: title, control: .addable(control(id, title, symbol)))
    }

    private static let held = SettingsList([
        control(11, "Do Not Disturb", "moon"),
        control(12, "Power Off", "power", isRemovable: false),
        control(13, "Torch", "flashlight.on.fill"),
        control(14, "Music Controls", "music.note"),
        control(15, "Timers", "timer"),
    ])

    private static let controlPage = SettingsPage(number: controls, title: "Controls", rows: [
        SettingsRow(id: 1, title: "Controls", control: .list(held)),
        SettingsRow(id: 2, title: "Available", control: .header),
        offer(addable, "Stopwatch", "stopwatch"),
        offer(4, "Compass", "safari"),
        offer(5, "Wallet", "creditcard"),
    ])

    private static let favorites = SettingsList([
        SettingsListItem(id: 1, title: "Run", isRemovable: true),
        SettingsListItem(id: 2, title: "Bike", isRemovable: true),
        SettingsListItem(id: 3, title: "Pool Swim", isRemovable: true),
        SettingsListItem(id: 4, title: "Hike", isRemovable: true),
        SettingsListItem(id: 5, title: "Strength", isRemovable: true),
    ])

    private static let made: [SettingsPage] = [
        SettingsPage(number: 36352, title: "Watch Settings", rows: [
            link(1, "Sounds", 11, value: "Tones"),
            link(2, "Backlight", 12),
            link(3, "System", system),
            SettingsRow(id: 7, title: "Notifications & Alerts", value: "Calls, Texts, Apps",
                        control: .link(SettingsAddress(page: 21))),
            SettingsRow(id: 4, title: "Watch Face", value: "Analog"),
            SettingsRow(id: 5, title: "Gadgets", control: .header),
            link(6, "Power Manager", 19),
            link(8, "Activities & Apps", activities),
            link(9, "Controls", controls),
        ]),
        controlPage,
        activityList,
        activity(run, "Run"),
        activity(bike, "Bike"),
        SettingsPage(number: order, title: "Reorder", rows: [
            SettingsRow(id: 1, title: "Favorites", control: .list(favorites)),
        ]),
        SettingsPage(number: system, title: "System", rows: [
            SettingsRow(id: 1, title: "Auto Lock", control: .toggle(isOn: false, confirmation: nil)),
            SettingsRow(id: 2, title: "Activity Tracking", control: .toggle(isOn: true, confirmation: sure)),
            choice(3, "Time Format", ["12-Hour", "24-Hour", "UTC"], 0),
            choice(longChoice, "Language", ["English", "Français", "Deutsch", "Italiano", "Español", "Nederlands",
                                            "Português", "Polski", "Svenska", "Dansk", "Norsk", "Suomi"], 0,
                   closes: false),
            SettingsRow(id: 5, title: "Units", control: .header),
            SettingsRow(id: 6, title: "Weight", value: "155.4 lbs",
                        control: .decimal(SettingsNumber(155.4, least: 66, most: 550, step: 0.1, digits: 1,
                                                         unit: "lbs"))),
            SettingsRow(id: 7, title: "Max. HR", value: "180 bpm",
                        control: .wholeNumber(SettingsNumber(180, least: 100, most: 220, unit: "bpm"))),
            SettingsRow(id: duration, title: "Countdown", value: "1:30",
                        control: .duration(SettingsSpan(90, most: 3600))),
            SettingsRow(id: 9, title: "Sleep Time", value: "10:30 PM",
                        control: .timeOfDay(seconds: 81_000, is24Hour: false)),
            SettingsRow(id: 10, title: "Birth Date", value: "2/3/1990",
                        control: .date(SettingsDate(year: 1990, month: 2, day: 3),
                                       earliest: SettingsDate(year: 1920, month: 1, day: 1),
                                       latest: SettingsDate(year: 2015, month: 12, day: 31))),
            SettingsRow(id: 11, title: "Height", value: "180 cm", control: .height(180, isImperial: false)),
            SettingsRow(id: 12, title: "Device Name", value: "Trail Watch",
                        control: .text(SettingsText("Trail Watch", limit: 15))),
            SettingsRow(id: 13, title: "Reset", control: .header),
            SettingsRow(id: 14, title: "Restore Defaults", control: .action(sure)),
            SettingsRow(id: 15, title: "Find Sensors", control: .action(nil)),
            SettingsRow(id: 16, title: "Shortcut", value: "None", isDisabled: true,
                        control: .link(SettingsAddress(page: 11))),
            SettingsRow(id: 17, title: "Software Version", value: "11.09"),
        ]),
        SettingsPage(number: 11, title: "Sounds", rows: [
            SettingsRow(id: 1, title: "Key Tones", control: .toggle(isOn: true, confirmation: nil)),
            SettingsRow(id: 2, title: "Alert Tones", control: .toggle(isOn: true, confirmation: nil)),
            choice(3, "Vibration", ["Off", "Low", "High"], 2),
        ]),
        SettingsPage(number: 12, title: "Backlight", rows: [
            choice(1, "Brightness", ["Low", "Medium", "High"], 1),
            SettingsRow(id: 2, title: "Timeout", value: "0:08",
                        control: .duration(SettingsSpan(8, least: 4, most: 60))),
        ]),
        SettingsPage(number: 19, title: "Power Manager", rows: [
            SettingsRow(id: 1, title: "Battery Saver", control: .toggle(isOn: false, confirmation: nil)),
            SettingsRow(id: 2, title: "Battery Percentage", control: .toggle(isOn: true, confirmation: nil)),
        ]),
        SettingsPage(number: 21, title: "Notifications", rows: [
            SettingsRow(id: 1, title: "Status", control: .toggle(isOn: true, confirmation: nil)),
            choice(2, "General Use", ["Off", "Calls and Texts", "Calls, Texts, Apps"], 2),
            choice(3, "During Activity", ["Off", "Calls and Texts", "Calls, Texts, Apps"], 1),
        ]),
    ]
}
