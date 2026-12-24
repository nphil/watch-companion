import Foundation

public typealias CFAbsoluteTime = Double

open class CBUUID: NSObject { public init(string: String) {} }
public struct CBError: Error {
    public enum Code: Int { case invalidParameters = 1, connectionTimeout = 6, connectionFailed = 10, encryptionTimedOut = 15 }
    public var code: Code { .invalidParameters }
}
public enum CBManagerState: Int { case unknown, resetting, unsupported, unauthorized, poweredOff, poweredOn }
open class CBManager: NSObject { open var state: CBManagerState { .poweredOn } }
open class CBPeer: NSObject { open var identifier: UUID { UUID() } }
public enum CBPeripheralState: Int { case disconnected, connecting, connected, disconnecting }
public enum CBCharacteristicWriteType: Int { case withResponse, withoutResponse }
open class CBAttribute: NSObject { open var uuid: CBUUID { CBUUID(string: "") } }
open class CBCharacteristic: CBAttribute {
    open var value: Data? { nil }
    open var isNotifying: Bool { false }
}
open class CBService: CBAttribute { open var characteristics: [CBCharacteristic]? { nil } }

open class CBPeripheral: CBPeer {
    weak open var delegate: (any CBPeripheralDelegate)?
    open var name: String? { nil }
    open var state: CBPeripheralState { .connected }
    open var services: [CBService]? { nil }
    open var canSendWriteWithoutResponse: Bool { true }
    open var ancsAuthorized: Bool { true }
    open func discoverServices(_ services: [CBUUID]?) {}
    open func discoverCharacteristics(_ characteristics: [CBUUID]?, for service: CBService) {}
    open func setNotifyValue(_ enabled: Bool, for characteristic: CBCharacteristic) {}
    open func writeValue(_ data: Data, for characteristic: CBCharacteristic, type: CBCharacteristicWriteType) {}
    open func maximumWriteValueLength(for type: CBCharacteristicWriteType) -> Int { 20 }
    open func readRSSI() {}
}

open class CBCentralManager: CBManager {
    public init(delegate: (any CBCentralManagerDelegate)?, queue: DispatchQueue?, options: [String: Any]? = nil) {}
    open var isScanning: Bool { false }
    open func retrievePeripherals(withIdentifiers identifiers: [UUID]) -> [CBPeripheral] { [] }
    open func retrieveConnectedPeripherals(withServices serviceUUIDs: [CBUUID]) -> [CBPeripheral] { [] }
    open func scanForPeripherals(withServices serviceUUIDs: [CBUUID]?, options: [String: Any]? = nil) {}
    open func stopScan() {}
    open func connect(_ peripheral: CBPeripheral, options: [String: Any]? = nil) {}
    open func cancelPeripheralConnection(_ peripheral: CBPeripheral) {}
}

public protocol CBCentralManagerDelegate: NSObjectProtocol {
    func centralManagerDidUpdateState(_ central: CBCentralManager)
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any])
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber)
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral)
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?)
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        timestamp: CFAbsoluteTime, isReconnecting: Bool, error: (any Error)?)
    func centralManager(_ central: CBCentralManager, didUpdateANCSAuthorizationFor peripheral: CBPeripheral)
}

public protocol CBPeripheralDelegate: NSObjectProtocol {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?)
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?)
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: (any Error)?)
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: (any Error)?)
    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: (any Error)?)
    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral)
    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService])
}

public let CBAdvertisementDataManufacturerDataKey = ""
public let CBAdvertisementDataLocalNameKey = ""
public let CBCentralManagerOptionShowPowerAlertKey = ""
public let CBCentralManagerOptionRestoreIdentifierKey = ""
public let CBCentralManagerRestoredStatePeripheralsKey = ""
public let CBConnectPeripheralOptionEnableAutoReconnect = ""
public let CBConnectPeripheralOptionRequiresANCS = ""
