import UIKit
import WatchData
import WatchLink

/// One brand of watch as the app needs it: how the picker finds it, how to talk to it and how to read its data.
struct WatchKind: Sendable {
    /// A watch the picker offers, found by the Bluetooth company it advertises. That number is listed in
    /// `project.yml` too.
    struct Entry: Sendable {
        let name: String
        let picture: ImageResource
        let companyID: UInt16
    }

    /// One Bluetooth channel: a service with one characteristic to write to and one that notifies.
    struct Channel: Sendable {
        let service, toWatch, fromWatch: String
    }

    /// Kept with the chosen watch, so it never changes.
    let id: String
    let entries: [Entry]
    /// In the order of `Packet.channel`.
    let channels: [Channel]
    /// The maker's own app, which has to let go of the watch first.
    let otherApp: String
    /// How to get the watch to its pairing screen, in Markdown.
    let pairingHint: String
    let conversation: ConversationFactory
    let reader: any WatchReader
}
