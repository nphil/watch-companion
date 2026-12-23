import WatchLink

/// Web requests of the apps on the watch (service 2, field 1) and their answers (field 2). The watch's own requests
/// (field 5: weather, satellite data) look different and are not read yet.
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
                          body: ask.data(4) ?? [], format: format, maxBytes: ask.number(5).flatMap { Int(exactly: $0) })
    }

    static func answer(_ answer: WebAnswer, to request: WebRequest) -> Fields {
        let (status, code, content): (Status, Int, [UInt8]?) = switch answer {
        case .text(let text) where text.utf8.count > min(request.maxBytes ?? .max, WatchObject.longestText):
            (.tooLong, 0, nil)
        case .text(let text): (.ok, 200, WatchObject.text(text).bytes)
        case .status(let code): (.ok, code, nil)
        case .unreachable: (.timedOut, 0, nil)
        }
        var fields = Fields().with(1, status.rawValue).with(2, UInt64(max(0, code)))
        if let content { fields = fields.with(3, data: content) }
        let format: UInt64 = switch request.format { case .object: 0; case .form: 1; case .text: 2; case .xml: 3 }
        // Field 5 is the size before compression: none.
        return Fields().with(2, Fields().with(2, fields.with(5, 0).with(6, format)))
    }

    /// Whether the journal may show only the size of this message: an address can hold a position. A later piece
    /// does not say what it is part of.
    static func mayBe(in message: Message) -> Bool {
        guard message.kind == .structuredRequest || message.kind == .structuredReply else { return false }
        var reader = ByteReader(message.payload)
        guard let piece = try? StructuredExchange.Piece(message.kind, &reader) else { return false }
        return piece.offset > 0 || piece.bytes.first == 0x12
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
