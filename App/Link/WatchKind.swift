import AppSources
import UIKit
import WatchData
import WatchLink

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
}
