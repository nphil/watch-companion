import GarminFiles
import GarminLink
import UIKit

extension WatchKind {
    static let garmin = WatchKind(
        id: "garmin",
        entries: [Entry(name: "Instinct", picture: .pickerWatch, broadcast: [0x87, 0x00, 0x11, 0xE9])],
        channels: [Channel(service: "6A4E2800-667B-11E3-949A-0800200C9A66",
                           toWatch: "6A4E2820-667B-11E3-949A-0800200C9A66",
                           fromWatch: "6A4E2810-667B-11E3-949A-0800200C9A66")],
        commonServices: ["180D", "1814"],
        otherApp: "Garmin Connect",
        pairingHint: "On the watch, hold MENU, then Connectivity, Phone, Pair Phone.",
        conversation: { GarminConversation(phone: $0, options: $1, resuming: $2) },
        reader: GarminReader(),
        appFile: { bytes in AppFile(bytes).map { ($0.id, $0.kind) } },
        appStore: AppStoreAddresses(about: { AppStore.about($0) },
                                    picture: { try AppStore.picture($0, answer: $1) }))
}
