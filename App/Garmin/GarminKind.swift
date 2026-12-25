import GarminFiles
import GarminHistory
import GarminLink
import UIKit

extension WatchKind {
    static let garmin = WatchKind(
        id: "garmin",
        entries: [Entry(name: "Instinct", picture: .pickerWatch, broadcast: [0x87, 0x00, 0x11, 0xE9])],
        channels: [Channel(service: "6A4E2800-667B-11E3-949A-0800200C9A66",
                           toWatch: "6A4E2820-667B-11E3-949A-0800200C9A66",
                           fromWatch: "6A4E2810-667B-11E3-949A-0800200C9A66"),
                   // For messages to its apps.
                   Channel(service: "6A4E8022-667B-11E3-949A-0800200C9A66",
                           toWatch: "6A4E4C80-667B-11E3-949A-0800200C9A66",
                           fromWatch: "6A4ECD28-667B-11E3-949A-0800200C9A66", isExtra: true)],
        commonServices: ["180D", "1814"],
        otherApp: "Garmin Connect",
        pairingHint: "On the watch, hold MENU, then Connectivity, Phone, Pair Phone.",
        conversation: { GarminConversation(phone: $0, options: $1, resuming: $2) },
        reader: GarminReader(),
        appFile: { bytes in AppFile(bytes).map { ($0.id, $0.kind) } },
        appStore: AppStoreAddresses(about: { AppStore.about($0) },
                                    picture: { try AppStore.picture($0, answer: $1) }),
        routes: RouteFiles(list: "Courses", write: { CourseFile.write($0, created: $1) }, read: { CourseFile.read($0) }),
        workouts: WorkoutFiles(write: { WorkoutFile.write($0, created: $1) }, claims: { WorkoutFile.isWorkout($0) },
                               read: { WorkoutFile.read($0) }),
        history: HistorySupport(reader: GarminHistory(),
                                page: URL(string: "https://www.garmin.com/account/datamanagement/")!,
                                link: "Get it from Garmin", suffix: "fit"),
        appNotices: NoticeSwitch(page: 0x5_0052, row: 0, around: 75),
        weather: { WatchWeather.hours($0, $1) },
        faceHint: { "Hold MENU, then Watch Face, \($0)." },
        // First the ones never read: what "Edit" opens from the glances, activities to edit and to add, one activity's
        // data screens to edit. Then glances, controls, notifications, the morning report, system pages: rows of other
        // pages lead there. Last, because no row does: the start pages of alarms, activity tracking and the watch face.
        pagesForReport: [165, 146, 145, 2_555_997, 164, 3, 75, 65611, 177, 21, 22, 23, 24, 25, 85, 71, 72, 50,
                         36357, 36358, 36361])
}
