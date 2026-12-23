import Testing
@testable import GarminFiles
import WatchData

struct SpeedTests {
    /// A long hike: 30,000 recorded points, about 1.5 MB.
    static func activity(points: Int) -> [UInt8] {
        var file = writer(type: 4)
        for i in 0..<points {
            file.message(20, [
                .time(testTime + i), .i32(0, 500_000_000 + i), .i32(1, -900_000_000 - i), .u32(5, i * 120),
                .u32(73, 1200), .u32(78, 4000 + i % 100), .u8(3, 120), .u8(4, 70), .i8(13, 12), .u16(7, 200),
                .u8(53, 0), .u32(29, i), .u16(39, 100), .u16(41, 2000), .u16(83, 800), .u16(85, 9000),
            ], local: 1)
        }
        return file.file()
    }

    @Test func decodesALongActivity() throws {
        let bytes = Self.activity(points: 30_000)
        var best = Duration.seconds(1000)
        for _ in 0..<5 {
            var count: Int?
            let took = try ContinuousClock().measure {
                count = try GarminFile(bytes).activity?.track.count
            }
            #expect(count == 30_000)
            best = min(best, took)
        }
        print("decoded \(bytes.count) bytes, 30000 points, in \(best)")
    }
}
