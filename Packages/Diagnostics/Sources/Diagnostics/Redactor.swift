import Foundation

/// The net under the journal before a line leaves the phone: addresses lose what follows the host, which can hold a
/// token or a position, and tokens and passwords go. What names people or places has to be left out by whoever writes
/// the line.
public enum Redactor {
    public static func redact(_ text: String) -> String {
        let text = maskingPath(text)
        guard ["://", "token", "tk_", "bearer", "key", "pass", "secret", "auth"]
            .contains(where: { text.range(of: $0, options: .caseInsensitive) != nil }) else { return text }
        return rules.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
    }

    /// Of the path in an "Internet:" line only the words stay: a part with a number in it, or a long one, can be a
    /// token or a position.
    private static func maskingPath(_ text: String) -> String {
        guard let start = text.range(of: "Internet: "), let slash = text[start.upperBound...].firstIndex(of: "/")
        else { return text }
        let end = text[slash...].firstIndex(of: " ") ?? text.endIndex
        let path = text[slash..<end].split(separator: "/", omittingEmptySubsequences: false)
            .map { $0.count <= 3 || $0.count <= 24 && !$0.contains(where: \.isNumber) ? $0 : "…" }
            .joined(separator: "/")
        return text.replacingCharacters(in: slash..<end, with: path)
    }

    private static let rules = [
        // Scheme and host stay; user, path, query and fragment go.
        (#"([A-Za-z][A-Za-z0-9+.-]*://)(?:[^/\s"'<>@]*@)?([^/\s"'<>?#]+)[/?#][^\s"'<>]+"#, "$1$2/…"),
        (#"([A-Za-z][A-Za-z0-9+.-]*://)[^/\s"'<>@]*@"#, "$1"),
        (#"(?i)\b(bearer\s+)[A-Za-z0-9._~+/=-]+"#, "$1…"),
        (#"\btk_[A-Za-z0-9]{8,}"#, "tk_…"),
        (#"(?i)\b((?:[a-z_-]*token|[a-z_-]*key|password|passwd|secret|authorization)["']?\s*[=:]\s*["']?)(?!bearer\b)[^\s&,;"'}…]+"#,
         "$1…"),
    ]
}
