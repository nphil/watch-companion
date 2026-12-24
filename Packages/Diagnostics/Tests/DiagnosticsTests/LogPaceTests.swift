import Testing
@testable import Diagnostics

struct LogPaceTests {
    @Test func onScreenAfterTenSecondsAndAProblemWithinOne() {
        var pace = LogPace()
        #expect(pace.due(inFront: true, now: 100) == nil)
        pace.arrived(.normal, at: 100)
        pace.arrived(.normal, at: 105)
        #expect(pace.due(inFront: true, now: 105) == 110)
        pace.arrived(.problem, at: 106)
        #expect(pace.due(inFront: true, now: 106)! <= 107)
    }

    @Test func inTheBackgroundAtTheEndOfAWakeUpAtMostEveryFiveMinutes() {
        var pace = LogPace(sent: 1000)
        pace.arrived(.normal, at: 1100)
        #expect(pace.due(inFront: false, now: 1100) == nil)
        pace.arrived(.normal, at: 1400)
        #expect(pace.due(inFront: false, now: 1400) == 1402)
        pace.arrived(.normal, at: 1401)
        #expect(pace.due(inFront: false, now: 1401) == 1403)
        // A wake-up that keeps writing still sends.
        for time in stride(from: 1402.0, through: 1420, by: 1) { pace.arrived(.normal, at: time) }
        #expect(pace.due(inFront: false, now: 1420)! <= 1420)
    }

    @Test func linesThatCameWhileAMessageWentWaitTheirTurn() {
        var pace = LogPace()
        pace.arrived(.normal, at: 1000)
        pace.arrived(.normal, at: 1010.2)
        pace.succeeded(at: 1011, isEmpty: false, hasProblem: false)
        #expect(pace.due(inFront: true, now: 1011) == 1021)
    }

    @Test func aProblemGoesAtOnceAlsoWithinTheFiveMinutes() {
        var pace = LogPace(sent: 1000)
        pace.arrived(.problem, at: 1001)
        #expect(pace.due(inFront: false, now: 1001)! <= 1002)
        pace.succeeded(at: 1002, isEmpty: true, hasProblem: false)
        #expect(pace.due(inFront: false, now: 1003) == nil)
    }

    @Test func aServerOutOfReachIsTriedAgainOnlyAfterMinutes() {
        var pace = LogPace()
        pace.arrived(.problem, at: 0)
        pace.failed(at: 1)
        #expect(pace.due(inFront: true, now: 2) == 181)
        #expect(pace.due(inFront: false, now: 2) == nil)
        let early = pace.take(now: 2), later = pace.take(now: 181)
        #expect(!early && later)
        // The wait holds across a launch.
        var next = LogPace(blockedUntil: pace.blockedUntil)
        next.arrived(.problem, at: 100)
        #expect(next.due(inFront: false, now: 100) == nil)
        next.failed(at: 100, retryAfter: 10_000)
        #expect(next.due(inFront: true, now: 100) == 3700)
        next.unblock()
        #expect(next.due(inFront: true, now: 101) == 101)
    }

    @Test func staysInsideTheServersLimit() {
        var pace = LogPace()
        var sent = 0
        for second in 0..<600 {
            while pace.take(now: Double(second)) { sent += 1 }
        }
        // 30 at once, then one every ten seconds.
        #expect(sent == 89)
    }
}
