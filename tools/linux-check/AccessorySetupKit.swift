import UIKit

public struct ASBluetoothCompanyIdentifier: RawRepresentable, Sendable {
    public var rawValue: UInt16
    public init(_ value: UInt16) { rawValue = value }
    public init(rawValue: UInt16) { self.rawValue = rawValue }
}

open class ASAccessory: NSObject {
    public struct SupportOptions: OptionSet, Sendable {
        public var rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
        public static var bluetoothPairingLE: Self { Self(rawValue: 2) }
    }

    open var bluetoothIdentifier: UUID? { nil }
}

public enum ASAccessoryEventType: Int { case unknown, activated, invalidated, accessoryAdded, accessoryRemoved }

open class ASAccessoryEvent: NSObject {
    open var eventType: ASAccessoryEventType { .unknown }
    open var accessory: ASAccessory? { nil }
    open var error: (any Error)? { nil }
}

open class ASDiscoveryDescriptor: NSObject {
    open var bluetoothCompanyIdentifier = ASBluetoothCompanyIdentifier(0)
    open var supportedOptions: ASAccessory.SupportOptions = []
}

open class ASPickerDisplayItem: NSObject {
    public init(name: String, productImage: UIImage, descriptor: ASDiscoveryDescriptor) {}
}

open class ASAccessorySession: NSObject {
    open var accessories: [ASAccessory] { [] }
    open func activate(on queue: DispatchQueue, eventHandler: @escaping (ASAccessoryEvent) -> Void) {}
    open func showPicker(for items: [ASPickerDisplayItem]) async throws {}
}
