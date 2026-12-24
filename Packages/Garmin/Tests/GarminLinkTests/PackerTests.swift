import Foundation
import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

struct PackerTests {
    /// Like an answer with map pieces: Base64 between a few other bytes.
    private func answer(_ size: Int) -> [UInt8] {
        var noise = SystemRandomNumberGenerator()
        let raw = Data((0..<size).map { _ in UInt8.random(in: 0...255, using: &noise) })
        return WatchObject.text(raw.base64EncodedString()).bytes
    }

    @Test(arguments: Packing.allCases, [0, 1, 2, 3, 100, 149, 150, 151, 5000, 49_000])
    func comesOutAsItWentIn(packing: Packing, size: Int) {
        let content = answer(size), packed = Packer.pack(content, as: packing)
        #expect(Unpacker.unpack(packed, as: packing) == content)
        if size >= 5000 { #expect(packed.count < size + size / 150 + 120, "as small as the bytes behind the text, nearly") }
        #expect(packed.count <= content.count + 60)
    }

    @Test func takesWhatIsNotBase64AsItIs() {
        for content in [[], [0], Array("Northwood, 5,120' / \u{e9}".utf8), [UInt8](repeating: 7, count: 70_000)] {
            #expect(Unpacker.unpack(Packer.pack(content, as: .zlib), as: .zlib) == content)
        }
    }

    /// Unpacked by zlib itself once: both of ours could share a mistake.
    @Test func writesWhatOthersCanRead() {
        let content = Array(("<" + String(repeating: "Phone/watch+0123456789=", count: 12) + ">").utf8)
        #expect(Data(Packer.pack(content, as: .gzip)).base64EncodedString() == Self.checked)
    }

    private static let checked = """
        H4sIAAAAAAAA/wABAP7/PATBJYKEAAAAwAcRDpdwAXd3Gu7uvH5nrGaeyr87PfIGACEYQTGcIKl/q5mn8u9Oj7wBQAhGUAwnSOrf\
        auap/LvTI28AEIIRFMMJkvq3mnkq/+70yBsAhGAExXCCpP6tZp7Kvzs98gYAIRhBMZwgqX+rmafy706PvAFACEZQDCdI6t9q5qn8\
        u9MjbwAQghEUwwmS+reaeSr/7vTIGwCEYATFcIKk/q1mnsq/Oz3yBgAhGEExnCCpf6uZp/LvTo+8AUAIRlAMJ0jq32rmqfy70yNv\
        ABCCERTDCZL6t5p5Kv/u9MgbAIRgBMVwgqT+fwEBAP7/Pum5I5sWAQAA
        """
}
