import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Goes through an XML file for the readers of GPX, TCX and KML. A reader says which elements it wants the text of and
/// takes it where they end. Elements carry their names without a prefix: `gpx:trkpt` is a `trkpt`.
class XMLWalk: NSObject, XMLParserDelegate {
    var draft = RouteDraft()
    /// The elements around the one being read.
    private(set) var path: [String] = []
    /// What the element being read holds, gathered only where it is wanted.
    private var text: String?
    private var isWhole = false
    /// How deep inside a maker's own additions, which may name anything like the format's own elements.
    private var foreign = 0

    /// The element an element stands in.
    var around: String { path.last ?? "" }

    /// True to get the element's text.
    func begin(_ element: String, _ attributes: [String: String]) -> Bool { false }

    func end(_ element: String, _ text: String) {}

    /// False for anything that is not a whole file with this outer element.
    func read(_ data: Data, root: String) -> Bool {
        guard data.count <= RouteReader.sizeLimit, let text = Self.safe(data), Self.root(text) == root else { return false }
        // Fed from a stream, in pieces: handed more than 10 MB at once, the XML library of Linux gives up.
        let parser = XMLParser(stream: InputStream(data: text))
        parser.delegate = self
        // A file cut off can parse without an error: the outer element has to have ended too.
        return parser.parse() && isWhole && !draft.isTooBig
    }

    /// The file as the parser may have it: UTF-8 without a declaration, so that the XML library converts nothing and
    /// what is checked here is what it reads. Foundation's parser on Linux crashes on a name that is not UTF-8 and on a
    /// processing instruction with nothing in it (`<?x?>`). Nil for a file with either.
    private static func safe(_ data: Data) -> Data? {
        var text = data
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            guard data.count.isMultiple(of: 2), let string = String(data: data, encoding: .utf16) else { return nil }
            text = Data(string.utf8)
        } else {
            if data.starts(with: [0xEF, 0xBB, 0xBF]) { text = data.dropFirst(3) }
            // Some older programs write a western encoding and say so.
            let start = String(decoding: text.prefix(100).prefix { $0 != UInt8(ascii: ">") }, as: UTF8.self).lowercased()
            if start.hasPrefix("<?xml"), start.contains("iso-8859-1") || start.contains("windows-1252") {
                let encoding: String.Encoding = start.contains("1252") ? .windowsCP1252 : .isoLatin1
                guard let string = String(data: text, encoding: encoding) else { return nil }
                text = Data(string.utf8)
            } else if String(validating: text, as: UTF8.self) == nil {
                return nil
            }
        }
        if text.starts(with: "<?xml ".utf8) {
            guard let end = text.range(of: Data("?>".utf8)) else { return nil }
            text = text[end.upperBound...]
        }
        guard !text.contains(0) else { return nil }
        let open = Data("<?".utf8), blanks: [UInt8] = [9, 10, 13, 32], question = UInt8(ascii: "?")
        var from = text.startIndex
        while let found = text.range(of: open, in: from..<text.endIndex) {
            var at = found.upperBound
            while at < text.endIndex, text[at] != question, !blanks.contains(text[at]) { at += 1 }
            while at < text.endIndex, blanks.contains(text[at]) { at += 1 }
            if text[at...].starts(with: "?>".utf8) { return nil }
            from = found.upperBound
        }
        return text
    }

    /// The name of the outer element. Nil when a document type stands before it: none of these formats has one, and it
    /// is where entities are declared that load other files or unfold without end.
    static func root(_ data: Data) -> String? {
        // Without the zeros of UTF-16 and the byte order marks, the signs that matter are plain ASCII.
        let start = data.prefix(65_536).filter { $0 != 0 && $0 < 0x80 }
        var at = start.startIndex
        func skip(past end: String) -> Bool {
            guard let found = start[at...].firstRange(of: Data(end.utf8)) else { return false }
            at = found.upperBound
            return true
        }
        while let open = start[at...].firstIndex(of: UInt8(ascii: "<")) {
            at = open
            if start[at...].starts(with: "<?".utf8) {
                guard skip(past: "?>") else { return nil }
            } else if start[at...].starts(with: "<!--".utf8) {
                guard skip(past: "-->") else { return nil }
            } else if start[at...].starts(with: "<!".utf8) {
                return nil
            } else {
                let name = start[(at + 1)...].prefix { ![9, 10, 13, 32, UInt8(ascii: ">"), UInt8(ascii: "/")].contains($0) }
                return local(String(decoding: name, as: UTF8.self))
            }
        }
        return nil
    }

    private static func local(_ element: String) -> String {
        guard element.utf8.contains(UInt8(ascii: ":")), let colon = element.lastIndex(of: ":") else { return element }
        return String(element[element.index(after: colon)...])
    }

    final func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                      qualifiedName: String?, attributes: [String: String]) {
        let element = Self.local(element)
        text = nil
        if foreign > 0 || element == "extensions" || element == "Extensions" || element == "ExtendedData" {
            foreign += 1
        } else if begin(element, attributes) {
            text = ""
        }
        path.append(element)
        if draft.isTooBig { parser.abortParsing() }
    }

    final func parser(_ parser: XMLParser, foundCharacters characters: String) {
        text?.append(characters)
    }

    final func parser(_ parser: XMLParser, foundCDATA block: Data) {
        text?.append(String(decoding: block, as: UTF8.self))
    }

    final func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        let element = Self.local(element)
        path.removeLast()
        if path.isEmpty { isWhole = true }
        if foreign > 0 {
            foreign -= 1
            return
        }
        var value = text ?? ""
        text = nil
        // Most values stand bare, and trimming every height would take longer than reading it.
        if value.first?.isWhitespace == true || value.last?.isWhitespace == true {
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        end(element, value)
    }
}
