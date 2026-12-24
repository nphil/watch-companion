import Foundation
import WatchLink

/// Web requests and their answers (service 2): of the apps on the watch (field 1, answered in 2), and the watch's own
/// (field 5, answered in 6).
enum WebMessage {
    private enum Status: UInt64 {
        case ok = 100, timedOut = 300, tooLong = 402
    }

    /// `request` is the watch's whole message; nil when it is about something else.
    static func request(_ request: Fields, id: UInt16) -> WebRequest? {
        guard let ask = request[2]?[1], let address = ask.text(1) else { return nil }
        let methods: [WebRequest.Method] = [.get, .put, .post, .delete, .patch, .head]
        let formats: [WebRequest.Format] = [.object, .form, .text, .xml]
        guard let method = ask.number(2).flatMap({ methods.at($0 &- 1) }), let format = formats.at(ask.number(8) ?? 0)
        else { return nil }
        return WebRequest(id: Int(id), method: method, address: address, headers: headers(ask.data(3) ?? []),
                          body: ask.data(4) ?? [], format: format, maxBytes: ask.number(5).flatMap { Int(exactly: $0) },
                          takesPacked: ask.number(7) == 1)
    }

    static func answer(_ answer: WebAnswer, to request: WebRequest) -> Fields {
        let (status, code, content): (Status, Int, [UInt8]?) = switch answer {
        case .text(let text) where text.utf8.count > min(request.maxBytes ?? .max, WatchObject.longestText),
             .packed(let text, _) where text.utf8.count > min(request.maxBytes ?? .max, WatchObject.longestText):
            (.tooLong, 0, nil)
        case .text(let text), .packed(let text, _): (.ok, 200, WatchObject.text(text).bytes)
        case .status(let code), .content(_, let code, _): (.ok, code, nil)
        case .unreachable: (.timedOut, 0, nil)
        }
        var fields = Fields().with(1, status.rawValue).with(2, UInt64(max(0, code))), unpacked = 0
        if let content, case .packed(_, let packing) = answer {
            fields = fields.with(3, data: Packer.pack(content, as: packing))
            unpacked = content.count
        } else if let content {
            fields = fields.with(3, data: content)
        }
        let format: UInt64 = switch request.format { case .object: 0; case .form: 1; case .text, .raw: 2; case .xml: 3 }
        // Field 5 is the size before packing, 0 when it is not packed.
        return Fields().with(2, Fields().with(2, fields.with(5, UInt64(unpacked)).with(6, format)))
    }

    // MARK: The watch's own

    private enum OwnStatus: UInt64 {
        case ok = 100, timedOut = 200, tooLong = 300
    }

    /// What the watch gets for itself. All else it asks for stays refused: its owner's contacts, tracking, registrations
    /// and logs.
    private static let server = "https://api.gcs.garmin.com/"
    private static let passedOn = ["weather/", "ephemeris/"]

    /// `wantsTransfer`: the content is not to stand in the answer; the watch fetches it piece by piece.
    static func ownRequest(_ request: Fields, id: UInt16) -> (request: WebRequest, wantsTransfer: Bool)? {
        let methods: [WebRequest.Method] = [.get, .put, .post, .delete, .patch, .head]
        guard let ask = request[2]?[5], let address = ask.text(1), passedOn.contains(where: { address.hasPrefix(server + $0) }),
              let method = methods.at((ask.number(3) ?? 1) &- 1) else { return nil }
        let headers = ask.list(5).reduce(into: [String: String]()) { all, header in
            if let name = header.text(1) { all[name] = header.text(2) ?? "" }
        }
        let own = WebRequest(id: Int(id), method: method, address: address, headers: headers,
                             body: ask.data(7) ?? ask.data(4) ?? [], format: .raw,
                             maxBytes: ask.integer(2).flatMap { $0 > 0 ? $0 : nil })
        return (own, ask.number(6) == 1)
    }

    /// `transfer`: the number under which the watch can fetch the content.
    static func ownAnswer(_ answer: WebAnswer, to request: WebRequest, transfer: UInt64? = nil) -> Fields {
        let (result, status, content, headers): (OwnStatus, Int, [UInt8]?, [String: String]) = switch answer {
        case .content(let bytes, _, _) where bytes.count > request.maxBytes ?? .max: (.tooLong, 0, nil, [:])
        case .content(let bytes, let status, let headers): (.ok, status, bytes, headers)
        case .text(let text), .packed(let text, _): (.ok, 200, Array(text.utf8), [:])
        case .status(let code): (.ok, code, nil, [:])
        case .unreachable: (.timedOut, 0, nil, [:])
        }
        var fields = Fields().with(1, result.rawValue)
        if status > 0 { fields = fields.with(2, UInt64(status)) }
        if let content {
            fields = if let transfer {
                fields.with(4, Fields().with(1, transfer).with(2, UInt64(content.count)))
            } else {
                fields.with(3, data: content)
            }
        }
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
            fields = fields.with(5, Fields().with(1, name).with(2, value))
        }
        return Fields().with(2, Fields().with(6, fields))
    }

    /// For the journal: where to, and the names of what comes along. Never a value: they hold the position and the
    /// watch's sign-in.
    static func outline(_ request: WebRequest, wantsTransfer: Bool) -> String {
        let parts = URLComponents(string: request.address)
        let asked = parts?.queryItems?.map(\.name).joined(separator: " ") ?? ""
        let headers = request.headers.map { "\($0.key) \($0.value.utf8.count)" }.sorted().joined(separator: ", ")
        return "Internet: \(request.method.rawValue) \(parts?.path ?? "") (\(asked)), headers: \(headers), "
            + "body \(request.body.count), most \(request.maxBytes ?? 0)\(wantsTransfer ? ", as a transfer" : "")"
    }

    private static func headers(_ bytes: [UInt8]) -> [String: String] {
        guard case .dictionary(let entries)? = WatchObject(bytes) else { return [:] }
        return entries.reduce(into: [:]) { headers, entry in
            guard case .text(let name) = entry.key else { return }
            switch entry.value {
            case .text(let value): headers[name] = value
            case .number(let value): headers[name] = String(value)
            default: break
            }
        }
    }
}

private extension Array {
    func at(_ index: UInt64) -> Element? { index < count ? self[Int(index)] : nil }
}
