import ActivityKit
import Glance

/// Something on its way to the watch, on the Lock Screen and in the Dynamic Island.
struct TransferAttributes: ActivityAttributes {
    typealias ContentState = TransferState
    var transfer: Transfer
}
