import AppSources
import Foundation
import UIKit
import WatchData
import WatchLink

/// Where a brand's store tells the picture of an app, by the app's ID and without a login.
struct AppStoreAddresses: Sendable {
    /// Nil for an ID the store cannot be asked about.
    let about: @Sendable (String) -> URL?
    /// The picture's address, out of the answer. Nil when it names none; throws when it is not the store's answer.
    let picture: @Sendable (String, Data) throws -> URL?
}

/// A brand's own file for a route.
struct RouteFiles: Sendable {
    /// What the watch calls the list they go to.
    let list: String
    /// The file a watch takes, and how many points of the line it holds.
    let write: @Sendable (Route, Date) -> (bytes: [UInt8], points: Int)
    /// Nil for anything that is not such a file.
    let read: @Sendable ([UInt8]) -> Route?
}

/// A brand's own file for a workout.
struct WorkoutFiles: Sendable {
    /// The file a watch takes.
    let write: @Sendable (Workout, Date) -> [UInt8]
    /// Whether a file says it is such a workout, readable or not.
    let claims: @Sendable ([UInt8]) -> Bool
    /// Nil for one that cannot be read.
    let read: @Sendable ([UInt8]) -> Workout?
}

/// The maker's export of a person's whole history.
struct HistorySupport: Sendable {
    let reader: any HistoryReader
    /// Where the person asks the maker for it, and what the link there says.
    let page: URL
    let link: String
    /// What a recording of its watches is called, without the dot.
    let suffix: String
}

/// One brand of watch as the app needs it: how to find it, how to talk to it and how to read its data.
struct WatchKind: Sendable {
    /// A watch the app looks for.
    struct Entry: Sendable {
        /// How its Bluetooth name starts.
        let name: String
        let picture: ImageResource
        /// How the company data it broadcasts starts: the company's number, then what tells the model.
        let broadcast: [UInt8]
    }

    /// One Bluetooth channel: a service with one characteristic to write to and one that notifies.
    struct Channel: Sendable {
        let service, toWatch, fromWatch: String
        /// The link works without this one.
        var isExtra = false
    }

    /// One switch among the watch's settings.
    struct NoticeSwitch: Sendable {
        let page, row: Int
        /// The page with calls, texts and how the watch tells of them.
        let around: Int
    }

    /// Kept with the chosen watch, so it never changes.
    let id: String
    let entries: [Entry]
    /// In the order of `Packet.channel`.
    let channels: [Channel]
    /// Standard services its watches have too: iOS may know a connected watch only by these.
    let commonServices: [String]
    /// The maker's own app, which has to let go of the watch first.
    let otherApp: String
    /// How to get the watch to its pairing screen, in one line.
    let pairingHint: String
    let conversation: ConversationFactory
    let reader: any WatchReader
    /// Reads an app's file. Nil for a brand whose watches take no apps.
    let appFile: AppShop.Reader?
    /// Nil for a brand without a store.
    let appStore: AppStoreAddresses?
    /// Nil for a brand whose watches take no routes.
    let routes: RouteFiles?
    /// Nil for a brand whose watches take no workouts.
    let workouts: WorkoutFiles?
    /// Nil for a brand whose history cannot be brought along.
    let history: HistorySupport?
    /// The watch's switch for what iOS sends it for apps, calls and texts aside, and the settings page around it. Nil for a
    /// brand where none is known.
    let appNotices: NoticeSwitch?
    /// The hours of the forecast, out of an answer to a request of the watch's own. Nil for any other answer.
    let weather: @Sendable (WebRequest, WebAnswer) -> [WeatherHour]?
    /// How to put a watch face on the watch by hand, in one line, for the app of this name.
    let faceHint: @Sendable (String) -> String
    /// Settings pages no screen of the app leads to yet: the page Test reads them for the report, in this order. The
    /// ones the watch may take badly come last.
    let pagesForReport: [Int]
}
