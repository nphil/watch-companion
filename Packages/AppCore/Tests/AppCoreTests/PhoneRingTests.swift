import Testing
@testable import AppCore

struct PhoneRingTests {
    @Test func ringsByAlarmOnlyWhenAllowed() {
        #expect(PhoneRing.way(.allowed) == .alarm)
        #expect(PhoneRing.way(.notAsked) == .notification)
        #expect(PhoneRing.way(.refused) == .notification)
    }

    @Test func asksOnlyInFrontAfterARingAndOnlyUntilAnswered() {
        #expect(PhoneRing.shouldAsk(.notAsked, hasRung: true, isInFront: true))
        #expect(!PhoneRing.shouldAsk(.notAsked, hasRung: false, isInFront: true))
        #expect(!PhoneRing.shouldAsk(.notAsked, hasRung: true, isInFront: false))
        #expect(!PhoneRing.shouldAsk(.allowed, hasRung: true, isInFront: true))
        #expect(!PhoneRing.shouldAsk(.refused, hasRung: true, isInFront: true))
    }

    @Test func ringsForAMinuteAtLeast() {
        #expect(PhoneRing.seconds(0) == 60)
        #expect(PhoneRing.seconds(30) == 60)
        #expect(PhoneRing.seconds(90) == 90)
    }
}
