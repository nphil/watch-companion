import Foundation
import Testing
@testable import GarminLink

struct AppStoreTests {
    private let id = "00112233445566778899aabbccddeeff"
    private let dashed = "00112233-4455-6677-8899-aabbccddeeff"

    @Test func asksByTheDashedID() {
        #expect(AppStore.about(id)?.absoluteString.hasSuffix("/asw/apps/" + dashed) == true)
        #expect(AppStore.about("../" + id.dropFirst(3)) == nil)
        #expect(AppStore.about("0011") == nil)
    }

    @Test func readsThePicture() throws {
        let file = "11111111-2222-3333-4444-555555555555"
        let answer = Data(#"{"id": "\#(dashed)", "typeId": "1", "iconFileId": "\#(file)"}"#.utf8)
        #expect(try AppStore.picture(id, answer: answer)?.absoluteString.hasSuffix("/\(dashed)/icon/\(file)") == true)
        #expect(try AppStore.picture(id, answer: Data("{}".utf8)) == nil)
        #expect(try AppStore.picture(id, answer: Data(#"{"iconFileId": "../x"}"#.utf8)) == nil)
        #expect(throws: (any Error).self) { try AppStore.picture(id, answer: Data("<html>".utf8)) }
    }
}
