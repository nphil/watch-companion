import Foundation
import Testing
import Trails
@testable import AppCore

struct TrailWishTests {
    private func miles(_ wish: TrailWish?) -> [Double]? {
        wish?.length.map { [$0.lowerBound, $0.upperBound].map { $0 == .infinity ? 999 : ($0 / 1609.344 * 10).rounded() / 10 } }
    }

    @Test func readsAWholeSentence() throws {
        let wish = try #require(TrailWish("An easy loop under 5 miles near Estes Park that I haven’t done", isImperial: true))
        #expect(wish.place == .named("Estes Park") && wish.onlyLoops && wish.onlyUnwalked && wish.grade == .easy)
        #expect(miles(wish) == [0, 5] && !wish.withTracks)
    }

    @Test(arguments: [
        ("a hike under five miles", [0, 5]), ("up to 3.5 mi", [0, 3.5]), ("at least 8 miles", [8, 999]),
        ("more than ten miles", [10, 999]), ("4 to 6 miles", [4, 6]), ("between 4 and 6 mi", [4, 6]), ("4 mi to 6 mi", [4, 6]),
        ("a 5-mile loop", [3.8, 6.3]), ("Three miles", [2.3, 3.8]), ("about 8 miles", [6, 10]), ("5k", [2.3, 3.9]),
        ("under 10 km", [0, 6.2]), ("no longer than 5 miles", [0, 5]), ("not more than 5 miles", [0, 5]),
        ("not less than 5 miles", [5, 999]), ("5 miles or less", [0, 5]), ("5 miles max", [0, 5]), ("5 miles or more", [5, 999]),
        ("5+ miles", [5, 999]), ("under five and a half miles", [0, 5.5]), ("at most 3 1/2 miles", [0, 3.5]),
        ("under half a mile", [0, 0.5]), ("3,5 km max", [0, 2.2]),
    ])
    func readsLengths(text: String, expected: [Double]) {
        #expect(miles(TrailWish(text, isImperial: true)) == expected)
    }

    @Test(arguments: [
        ("two hours", [3, 5]), ("less than 3 hours", [0, 6]), ("a couple of hours", [3, 5]), ("an hour", [1.5, 2.5]),
        ("under an hour and a half", [0, 3]), ("a 45 minute walk", [1.1, 1.9]), ("an easy half day", [6, 9.9]),
        ("a full day in the mountains", [9.9, 17.9]), ("a short walk", [0, 3]), ("a long hike", [6, 999]),
        ("not too long", [0, 6]), ("not too short", [3, 999]),
    ])
    func readsTimesAndWords(text: String, expected: [Double]) {
        #expect(miles(TrailWish(text, isImperial: true)) == expected)
    }

    @Test(arguments: [
        "an easy loop within 10 miles of Boulder", "an easy loop within an hour of Boulder", "easy loops 5 miles from Boulder",
        "an easy loop less than 30 minutes away from Boulder",
    ])
    func howFarAwayIsNoLength(text: String) {
        let wish = TrailWish(text, isImperial: true)
        #expect(wish?.length == nil && wish?.place == .named("Boulder") && wish?.onlyLoops == true)
    }

    @Test func countsInThePersonsUnitWhereNoneIsSaid() {
        #expect(TrailWish("something short", isImperial: false)?.length == 0..<5000)
        #expect(TrailWish("a long one", isImperial: false)?.length == 10_000..<Double.infinity)
    }

    @Test(arguments: [
        ("loops nearby", TrailWish.Place.nearby), ("easy trails near me", .nearby), ("a loop around here", .nearby),
        ("a loop close to home", .nearby), ("a loop within 5 miles of here", .nearby), ("a loop", .shown),
        ("in 2 hours a loop", .shown),
        ("at least 8 miles", .shown), ("a short hike in the morning", .shown), ("I want to go on a hard hike", .shown),
        ("a 3 mile hike in the area", .shown), ("Easy loop on Saturday", .shown), ("Something easy by myself", .shown),
    ])
    func readsWhereWithoutAName(text: String, place: TrailWish.Place) {
        #expect(TrailWish(text, isImperial: true)?.place == place)
    }

    @Test(arguments: [
        ("hard trails in the Rockies this weekend", "Rockies"), ("a 5 mile loop at Bear Lake", "Bear Lake"),
        ("short trails by Lake Tahoe, no dirt roads", "Lake Tahoe"), ("easy hike around Moab under 4 miles", "Moab"),
        ("moderate loop near Zion", "Zion"), ("moderate loop near zion under 4 miles", "zion"),
        ("at most 4 miles near Moab", "Moab"),
        ("easy, in the afternoon, by Bear Lake", "Bear Lake"), ("a loop on Mount Evans on Saturday", "Mount Evans"),
        ("a short one to Bridalveil Falls", "Bridalveil Falls"), ("easy trail in Moab Saturday", "Moab"),
        ("near Bear Lake easy loops", "Bear Lake"), ("Bear Lake loop", "Bear Lake"), ("easy loops Boulder", "Boulder"),
        ("a loop near Three Rivers", "Three Rivers"), ("easy trails near St. Mary's", "St. Mary's"),
    ])
    func readsNames(text: String, name: String) {
        #expect(TrailWish(text, isImperial: true)?.place == .named(name))
    }

    @Test(arguments: [("hikes near Boulder", TrailWish.Place.named("Boulder")), ("Find me some good trails nearby", .nearby),
                      ("Hiking in the Rockies", .named("Rockies"))])
    func readsAWishForAnyTrail(text: String, place: TrailWish.Place) throws {
        let wish = try #require(TrailWish(text, isImperial: true))
        #expect(wish.place == place && wish.length == nil && wish.grade == nil && !wish.onlyLoops && !wish.onlyUnwalked)
    }

    @Test func aNameSaysNothingElse() {
        let wish = TrailWish("a loop near Long Lake", isImperial: true)
        #expect(wish?.place == .named("Long Lake") && wish?.length == nil)
        let hard = TrailWish("something easy near Hard Creek", isImperial: true)
        #expect(hard?.place == .named("Hard Creek") && hard?.grade == .easy)
    }

    @Test(arguments: [
        ("easy", TrailGrade.easy), ("not too steep", .easy), ("something moderate", .moderate), ("a tough climb", .hard),
        ("very hard", .veryHard), ("not too easy", .moderate),
    ])
    func readsHowHard(text: String, grade: TrailGrade) {
        #expect(TrailWish(text, isImperial: true)?.grade == grade)
    }

    @Test func readsDirtRoadsBothWays() {
        #expect(TrailWish("long, dirt roads are fine", isImperial: true)?.withTracks == true)
        #expect(TrailWish("long, no dirt roads", isImperial: true)?.withTracks == false)
    }

    @Test(arguments: ["Denver", "Bear Lake", "bear lake", "Bridalveil Falls", "Mount Tamalpais State Park", "Loveland", "New York",
                      "", "80202", "Long Lake Rd", "Loop Road", "Three Rivers", "trail ridge road",
                      "mount evans in colorado"])
    func aPlaceIsNoWish(text: String) {
        #expect(TrailWish(text, isImperial: true) == nil)
    }
}
