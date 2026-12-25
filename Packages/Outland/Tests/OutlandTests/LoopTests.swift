import Foundation
import Testing
@testable import Outland
@testable import Trails
import WatchLink

/// Round trips in a made-up country.
@Suite struct LoopTests {
    private func loops(_ ways: [MadeUpWay], _ kilometres: ClosedRange<Double>, parking: (Double, Double)? = nil) async throws -> [Loop] {
        let folder = URL.temporaryDirectory.appending(path: "loops-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let finder = TrailFinder(keeping: folder, over: country(ways, parking: parking))
        var found: [Loop] = []
        for try await loops in finder.loops(near: place(0, 0), metres: kilometres.lowerBound * 1000...kilometres.upperBound * 1000) { found = loops }
        for loop in found {
            #expect(loop.line.first == loop.line.last && kilometres.contains(loop.metres / 1000))
            #expect(abs(loop.metres - (loop.line.distances().last ?? 0)) < 0.01)
        }
        #expect(Set(found.map(\.id)).count == found.count)
        return found
    }

    /// Around by four trails, across the edges of several tiles.
    private func square(_ west: Double, _ south: Double, _ side: Double, _ names: [String]) -> [MadeUpWay] {
        let corners = [(west, south), (west + side, south), (west + side, south + side), (west, south + side), (west, south)]
        return zip(zip(corners, corners.dropFirst()), names).flatMap { trail([$0.0, $0.1], $1) }
    }

    @Test func aRoundOverSeveralTrails() async throws {
        let ways = square(500, 0, 2000, ["Brook Trail", "Ridge Trail", "Ridge Trail", "Meadow Path"]) + trail([(0, 0), (500, 0)], "Mill Lane")
        let found = try await loops(ways + [way("minor", [(0, -900), (0, 900)])], 6...10, parking: (-20, 10)), loop = try #require(found.first)
        #expect(found.count == 1)
        #expect(abs(loop.metres - 9000) < 20)
        #expect(abs(loop.repeated - 500) < 60)
        #expect(loop.roads == 0)
        // It begins at the car park; the lane to the round is too short to be named after.
        #expect([loop.start, place(0, 0)].distances()[1] < 5)
        #expect(Set(loop.trails) == ["Brook Trail", "Ridge Trail", "Meadow Path"])
        #expect(try await loops(ways, 3...6, parking: (-20, 10)).isEmpty)
        #expect(try await loops(ways, 10...14, parking: (-20, 10)).isEmpty)
        #expect(try await loops(ways + [way("minor", [(0, -900), (0, 900)])], 6...10, parking: (-20, 10)) == found)
    }

    @Test func eachIsAnotherOne() async throws {
        // Two squares side by side: around one, around the other, and around both.
        let ways = square(0, 0, 1500, ["A", "B", "C", "D"].map { "\($0) Trail" }) + square(1500, 0, 1500, ["E", "F", "G", "B"].map { "\($0) Trail" })
        let found = try await loops(ways, 5...9.5, parking: (0, 0))
        #expect(found.count == 2 || found.count == 3)
        for (index, one) in found.enumerated() {
            for other in found[(index + 1)...] {
                // At least one of the two has much of its own.
                let shared = min(Walked([one.line]).share(of: other.line.map(\.point)), Walked([other.line]).share(of: one.line.map(\.point)))
                #expect(shared < 0.65)
            }
        }
    }

    @Test func onlyWhatIsWorthTheWay() async throws {
        let corners: [(Double, Double)] = [(0, 0), (2000, 0), (2000, 2000), (0, 2000), (0, 0)]
        // Around the block, over land that is closed, and there and back beside a stream.
        #expect(try await loops([way("minor", corners)], 6...10, parking: (0, 0)).isEmpty)
        #expect(try await loops([way("track", corners, ["access": "no"]), path("Closed Trail", corners)], 6...10, parking: (0, 0)).isEmpty)
        #expect(try await loops(trail([(0, 0), (4000, 0), (4000, 20), (0, 20), (0, 0)]), 6...10, parking: (0, 0)).isEmpty)
        // One side of it on a road is all right.
        let mixed = try await loops(trail([(0, 0), (2000, 0), (2000, 2000), (0, 2000)]) + [way("minor", [(0, 2000), (0, 0)])], 6...10, parking: (0, 0))
        #expect(mixed.count == 1 && abs((mixed.first?.roads ?? 0) - 2000) < 20)
    }

    @Test func aTrailheadWillDo() async throws {
        // No car park far and wide: it begins where the trail leaves the road.
        let found = try await loops(square(700, 0, 1500, Array(repeating: "Round Trail", count: 4)) + [way("minor", [(700, -2000), (700, 0)])], 5...7)
        #expect(found.count == 1 && [found[0].start, place(700, 0)].distances()[1] < 5 && found[0].trails == ["Round Trail"])
    }

    @Test func nothingThereAndNoNetwork() async throws {
        #expect(try await loops([], 4...8).isEmpty)
        let folder = URL.temporaryDirectory.appending(path: "loops-\(UUID().uuidString)", directoryHint: .isDirectory), web = country([])
        defer { try? FileManager.default.removeItem(at: folder) }
        web.trouble.withLock { $0 = { _ in throw URLError(.notConnectedToInternet) } }
        await #expect(throws: AreaError.unreachable) {
            for try await _ in TrailFinder(keeping: folder, over: web).loops(near: place(0, 0), metres: 4000...8000) {}
        }
    }

    @Test func aHoleInTheMapIsNoAnswer() async throws {
        // One side of the only round cannot be had: nobody knows whether there is one.
        let web = country(square(500, 0, 2000, ["Brook Trail", "Ridge Trail", "Ridge Trail", "Meadow Path"]), parking: (480, 0))
        let folder = URL.temporaryDirectory.appending(path: "loops-\(UUID().uuidString)", directoryHint: .isDirectory), tile = place(2500, 1000).point / OpenMap.edge
        defer { try? FileManager.default.removeItem(at: folder) }
        let finder = TrailFinder(keeping: folder, over: web), missing = "/14/\(Int(tile.x))/\(Int(tile.y))."
        web.trouble.withLock { $0 = { address in if address.contains(missing) { throw URLError(.timedOut) } } }
        await #expect(throws: AreaError.unreachable) { for try await _ in finder.loops(near: place(0, 0), metres: 6000...10_000) {} }
        web.trouble.withLock { $0 = { _ in } }
        var found: [Loop] = []
        for try await loops in finder.loops(near: place(0, 0), metres: 6000...10_000) { found = loops }
        #expect(found.count == 1)
    }
}
