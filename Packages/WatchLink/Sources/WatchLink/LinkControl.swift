/// The control channel: packets that start with 0. It hands out a numbered channel per service.
package enum LinkControl {
    /// Which program on the phone is talking. The watch echoes it, so programs on one phone can share the link.
    package static let client: UInt64 = 2

    package enum Service: UInt16, Sendable {
        case conversation = 1
    }

    package enum Reply: Equatable {
        case closedAll
        case registered(service: UInt16, status: UInt8, handle: UInt8)
        case closed(service: UInt16, handle: UInt8)
    }

    private enum Code: UInt8 {
        case register = 0, registered, close, closed, unknownHandle, closeAll, closedAll
    }

    /// Ends every channel this client left open, so a new conversation starts clean.
    package static func closeAll() -> [UInt8] {
        packet(.closeAll) + [0, 0, 0]
    }

    package static func register(_ service: Service) -> [UInt8] {
        var out = packet(.register)
        out.append(little: service.rawValue)
        out.append(2)  // reliable: numbered and acknowledged packets
        return out
    }

    /// Nil for anything that is not an answer to this client.
    package static func reply(_ packet: [UInt8]) -> Reply? {
        var reader = ByteReader(packet)
        guard (try? reader.read(UInt8.self)) == 0, let code = (try? reader.read(UInt8.self)).flatMap(Code.init),
              (try? reader.read(UInt64.self)) == client else { return nil }
        do throws(ByteReader.Truncated) {
            switch code {
            case .closedAll:
                return .closedAll
            case .registered:
                return .registered(service: try reader.read(), status: try reader.read(), handle: try reader.read())
            case .closed:
                return .closed(service: try reader.read(), handle: try reader.read())
            case .register, .close, .unknownHandle, .closeAll:
                return nil
            }
        } catch {
            return nil
        }
    }

    private static func packet(_ code: Code) -> [UInt8] {
        var out: [UInt8] = [0, code.rawValue]
        out.append(little: client)
        return out
    }
}
