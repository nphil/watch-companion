import GarminFiles
import GarminLink
import UIKit

extension WatchKind {
    static let garmin = WatchKind(
        id: "garmin",
        entries: [Entry(name: "Instinct 3 Solar", picture: .pickerWatch, companyID: 0x0087)],
        channels: [Channel(service: "6A4E2800-667B-11E3-949A-0800200C9A66",
                           toWatch: "6A4E2820-667B-11E3-949A-0800200C9A66",
                           fromWatch: "6A4E2810-667B-11E3-949A-0800200C9A66")],
        otherApp: "Garmin Connect",
        pairingHint: "On the watch, hold **MENU** and choose Connectivity, Phone, Pair Phone. Then tap below.",
        conversation: { GarminConversation(phone: $0, options: $1, resuming: $2) },
        reader: GarminReader())
}
