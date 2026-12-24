import Testing
@testable import Diagnostics

struct RedactorTests {
    @Test(arguments: [
        ("Link: ready", "Link: ready"),
        ("Internet: /weather/hourly 200, 12 bytes", "Internet: /weather/hourly 200, 12 bytes"),
        ("at https://user:pw@home.example.org:8123/api/webhook/abc123 now", "at https://home.example.org:8123/… now"),
        ("GET http://example.org?lat=1&lon=2 failed", "GET http://example.org/… failed"),
        ("https://example.org", "https://example.org"),
        ("Authorization: Bearer abc.def", "Authorization: Bearer …"),
        ("token=abc123&x=1", "token=…&x=1"),
        ("\"api_key\": \"abc\"", "\"api_key\": \"…\""),
        ("sent tk_abcdefgh12345 away", "sent tk_… away"),
        // What a watch app puts into a path: a webhook's secret, a position.
        ("Internet: POST /api/webhook/f00dcafe42 (lat lon)", "Internet: POST /api/webhook/… (lat lon)"),
        ("Internet: /v1/forecast/52.52,13.40 200", "Internet: /v1/forecast/… 200"),
    ])
    func takesOutAddressesAndSecrets(line: String, clean: String) {
        #expect(Redactor.redact(line) == clean)
    }

    @Test func groupsFilesForAttachments() {
        #expect(FileGroups.of([4, 4, 4, 20, 1], limit: 10) == [0..<2, 2..<3, 3..<4, 4..<5])
        #expect(FileGroups.of([], limit: 10).isEmpty)
    }
}
