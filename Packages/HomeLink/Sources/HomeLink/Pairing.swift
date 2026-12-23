import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// What Home Assistant's pairing link says. The app keeps it, the key in the Keychain.
public struct Pairing: Equatable, Sendable, CustomStringConvertible {
    public var webhook: String
    /// 32 secret bytes.
    public var key: [UInt8]
    public var internalAddress: URL?
    public var externalAddress: URL?

    public enum LinkError: Error, Equatable {
        case notAPairingLink
        /// A newer integration than this app knows.
        case unsupportedVersion
    }

    public init(webhook: String, key: [UInt8], internalAddress: URL?, externalAddress: URL?) {
        self.webhook = webhook
        self.key = key
        self.internalAddress = internalAddress
        self.externalAddress = externalAddress
    }

    /// Reads the text of the QR code.
    public init(link: String) throws(LinkError) {
        guard let parts = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme == "librewatch", parts.host == "pair" else { throw .notAPairingLink }
        var values: [String: String] = [:]
        for item in parts.queryItems ?? [] { values[item.name] = item.value }
        guard values["v"] == "1" else { throw values["v"] == nil ? .notAPairingLink : .unsupportedVersion }
        var base64 = (values["key"] ?? "").replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        func address(_ name: String) -> URL? {
            values[name].flatMap(URL.init(string:)).flatMap {
                ($0.scheme == "http" || $0.scheme == "https") && $0.host() != nil ? $0 : nil
            }
        }
        let inside = address("int"), outside = address("ext")
        guard let hook = values["hook"], !hook.isEmpty,
              hook.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              let key = Data(base64Encoded: base64), key.count == 32, inside != nil || outside != nil
        else { throw .notAPairingLink }
        self.init(webhook: hook, key: [UInt8](key), internalAddress: inside, externalAddress: outside)
    }

    /// Never shows the secrets.
    public var description: String { "Pairing" }

    /// The value of `X-LW-Sig`: HMAC-SHA256 over time, a dot and the body.
    func signature(time: String, body: Data) -> String {
        "v1=" + Self.hex(code(time: time, body: body))
    }

    func verifies(signature: String, time: String, body: Data) -> Bool {
        guard signature.hasPrefix("v1="), signature.utf8.count == 67 else { return false }
        var given = [UInt8]()
        var digits = signature.dropFirst(3)[...]
        while !digits.isEmpty {
            guard let byte = UInt8(digits.prefix(2), radix: 16) else { return false }
            given.append(byte)
            digits = digits.dropFirst(2)
        }
        // Compared in constant time by the library.
        return code(time: time, body: body) == Data(given)
    }

    private func code(time: String, body: Data) -> HMAC<SHA256>.MAC {
        var code = HMAC<SHA256>(key: SymmetricKey(data: key))
        code.update(data: Data((time + ".").utf8))
        code.update(data: body)
        return code.finalize()
    }

    static func hex(_ bytes: some Sequence<UInt8>) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var text: [UInt8] = []
        for byte in bytes { text += [digits[Int(byte >> 4)], digits[Int(byte & 15)]] }
        return String(decoding: text, as: UTF8.self)
    }

    static func sha256(_ data: Data) -> String { hex(SHA256.hash(data: data)) }
}
