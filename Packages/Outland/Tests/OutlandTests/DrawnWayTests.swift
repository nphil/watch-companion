import Outland
import Testing
@testable import Trails

@Suite struct DrawnWayTests {
    /// So many metres east and north of a place.
    private func at(_ east: Double, _ north: Double) -> MapPlace {
        MapPlace(latitude: 38.57 + north / 111_195, longitude: -78.29 + east / (111_195 * 0.78183))
    }

    private func line(_ places: (Double, Double)...) -> [MapPlace] { places.map { at($0.0, $0.1) } }

    /// 1000 m east with a bend, then 500 m north straight over the land.
    private var way: DrawnWay {
        var way = DrawnWay()
        way.begin(at: at(0, 0))
        way.add(Leg(line: line((0, 0), (400, 0), (1000, 0))), to: at(1000, 0))
        way.add(Leg(line: line((1000, 0), (1000, 500)), straight: [line((1000, 0), (1000, 500))]), to: at(1000, 500))
        return way
    }

    @Test func itGrowsWithEveryTouch() {
        var way = DrawnWay()
        #expect(way.line.isEmpty && way.places.isEmpty && way.end == nil && !way.isClosed)
        way.begin(at: at(0, 0))
        #expect(way.line == [at(0, 0)] && way.places == [at(0, 0)] && way.end == at(0, 0) && way.metres == 0 && !way.isClosed)
        way = self.way
        #expect(way.places == [at(0, 0), at(1000, 0), at(1000, 500)])
        // Where two legs meet there is one point, not two.
        #expect(way.line == line((0, 0), (400, 0), (1000, 0), (1000, 500)))
        #expect(abs(way.metres - 1500) < 3 && way.straight.count == 1 && !way.isClosed && !way.isThereAndBack)
    }

    @Test func aTouchCanBeTakenBack() {
        var way = way
        way.undo()
        #expect(way.end == at(1000, 0) && way.legs.count == 1 && way.straight.isEmpty)
        way.undo()
        #expect(way.end == at(0, 0) && way.start == at(0, 0))
        way.undo()
        #expect(way == DrawnWay())
        way.undo()
        #expect(way == DrawnWay())
    }

    @Test func itEndsWhereItBegan() {
        var back = way
        back.turnBack()
        #expect(back.isClosed && back.isThereAndBack && abs(back.metres - 3000) < 6)
        #expect(back.line == line((0, 0), (400, 0), (1000, 0), (1000, 500), (1000, 0), (400, 0), (0, 0)))
        #expect(back.legs.last?.straight == [line((1000, 500), (1000, 0))])
        back.undo()
        #expect(back == way)
        var loop = way
        // The map's own places are never exactly those that were touched.
        loop.add(Leg(line: line((1000.01, 500), (0, 500), (0.01, 0))), to: at(0, 0))
        #expect(loop.isClosed && !loop.isThereAndBack && loop.line.last == at(0, 0) && loop.line[3] == at(1000, 500))
        // Without a way there is none back.
        var empty = DrawnWay()
        empty.begin(at: at(0, 0))
        empty.turnBack()
        #expect(empty.legs.isEmpty)
    }

    @Test func itCanBeWalkedTheOtherWayRound() {
        var turned = way
        turned.reverse()
        #expect(turned.line == way.line.reversed() && turned.start == at(1000, 500) && turned.end == at(0, 0))
        #expect(turned.straight == [line((1000, 500), (1000, 0))] && turned.metres == way.metres)
        // The next touch goes on from its new end.
        turned.add(Leg(line: line((0, 0), (0, -100))), to: at(0, -100))
        #expect(turned.places.count == 4)
        turned.undo()
        turned.reverse()
        #expect(turned == way)
    }

    @Test func itIsCalledAfterItsTrails() {
        let canyon = Trail(id: "a", name: "Cedar Canyon Trail", way: line((0, 0), (1000, 0)))
        let ridge = Trail(id: "b", name: "High Ridge Path", way: line((1000, 0), (1000, 800)))
        let long = Trail(id: "c", name: "Coast to Coast Route", kind: .signed, way: line((-5000, 0), (1000, 0), (1000, 800), (9000, 800)))
        let side = Trail(id: "d", name: "Spring Trail", way: line((500, 0), (500, 100)))
        let all = [long, side, ridge, canyon]
        #expect(all.name(along: line((0, 0), (1000, 0))) == "Cedar Canyon Trail")
        #expect(all.name(along: line((0, 0), (1000, 0), (1000, 600))) == "Cedar Canyon and High Ridge")
        #expect(all.name(along: line((1000, 600), (1000, 0), (0, 0))) == "High Ridge and Cedar Canyon")
        // A hundred metres of another one are not worth a word.
        #expect(all.name(along: line((0, 0), (1000, 0), (1000, 100))) == "Cedar Canyon Trail")
        #expect(all.name(along: line((3000, 800), (6000, 800))) == "Coast to Coast Route")
        #expect(all.name(along: line((0, 3000), (1000, 3000))) == nil && all.name(along: [at(0, 0)]) == nil)
        // Beside the trail, as a line of one's own often is.
        #expect(all.name(along: line((0, 12), (1000, 12))) == "Cedar Canyon Trail")
    }
}
