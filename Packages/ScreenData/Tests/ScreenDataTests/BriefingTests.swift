import Foundation
import Testing
@testable import ScreenData

struct BriefingTests {
    static let midnight = 20_809 * 1440.0  // a Tuesday
    static let words = Words(locale: Locale(identifier: "en_US"))

    /// Hours of the forecast from `from` o'clock on: r rain, s snow, i ice, t thunder, - dry; one degree warmer each hour.
    static func sky(_ hours: String, from: Int) -> [Briefing.Hour] {
        zip(from..., hours).map { hour, letter in
            let sky: Briefing.Hour.Sky = switch letter {
            case "r": .rain
            case "s": .snow
            case "i": .ice
            case "t": .storm
            default: .dry
            }
            return Briefing.Hour(start: midnight + Double(hour * 60), sky: sky, celsius: Double(hour))
        }
    }

    static func facts(_ sky: [Briefing.Hour] = []) -> Briefing.Facts {
        var facts = Briefing.Facts()
        (facts.woke, facts.asleep, facts.usualSleep) = (midnight + 415, 450, 455)
        facts.vitals = [Vital(.variability, 60, usual: 50...70), Vital(.restingHeart, 52, usual: 48...54)]
        facts.hours = sky
        return facts
    }

    static func at(_ hour: Double, _ facts: Briefing.Facts) -> Briefing {
        Briefing(facts, now: midnight + hour * 60, words: words)
    }

    @Test func anOrdinaryMorningSaysSo() {
        let briefing = Self.at(7.5, Self.facts(Self.sky("-----------------", from: 7)))
        #expect(briefing.sentence == "All as usual, dry, 45° to 73°")
        #expect(briefing.line == "45° to 73°")
    }

    @Test func whatIsUnusualComesFirst() {
        var facts = Self.facts(Self.sky("-------rrr-------", from: 7))
        facts.asleep = 380
        facts.vitals = [Vital(.restingHeart, 60, usual: 48...54), Vital(.variability, 40, usual: 50...70)]
        facts.recovered = Self.midnight + 14.6 * 60
        let briefing = Self.at(7.5, facts)
        #expect(briefing.sentence == "1 h 15 min less sleep than usual, resting heart rate high, HRV low, "
            + "recovering until 3 PM, rain from 2 PM")
        #expect(briefing.line == "Sleep -1:15")
    }

    /// The usual range leaves out one day in ten at each end, so a value just beyond it is chance; and a pulse lower
    /// than usual is no news.
    @Test(arguments: [(Vital.Kind.variability, 48.0), (.variability, 90), (.restingHeart, 40), (.oxygen, 99)])
    func chanceAndGoodNewsStaySilent(kind: Vital.Kind, value: Double) {
        var facts = Self.facts()
        facts.vitals = [Vital(kind, value, usual: kind == .oxygen ? 94...97 : 50...70)]
        #expect(Self.at(8, facts).sentence == "All as usual")
    }

    @Test func nothingKnownIsNothingSaid() {
        #expect(Self.at(8, Briefing.Facts()) == Self.at(20, Briefing.Facts()))
        #expect(Self.at(8, Briefing.Facts()).sentence == nil && Self.at(8, Briefing.Facts()).line == nil)
        // Slept, but nothing to compare it with yet.
        var facts = Briefing.Facts()
        (facts.woke, facts.asleep) = (Self.midnight + 415, 300)
        #expect(Self.at(8, facts).sentence == nil)
    }

    /// From waking until noon, or for three hours after a long sleep.
    @Test func theSentenceBelongsToTheMorning() {
        var facts = Self.facts()
        #expect(Self.at(6.5, facts).sentence == nil && Self.at(7, facts).sentence != nil)
        #expect(Self.at(11.9, facts).sentence != nil && Self.at(12, facts).sentence == nil)
        facts.woke = Self.midnight + 11 * 60
        #expect(Self.at(13.9, facts).sentence != nil && Self.at(14, facts).sentence == nil)
    }

    @Test(arguments: [
        ("rrr--------", "rain until 10 AM", "Dry 10 AM"), ("-r-r-------", "rain from 8 AM", "Rain 8 AM"),
        ("r-r--------", "rain until 10 AM", "Dry 10 AM"), ("rrrrrrrrrrr", "rain all day", "Rain all day"),
        ("---rtr-----", "thunderstorm from 10 AM", "Storm 10 AM"), ("ss---------", "snow until 9 AM", "Dry 9 AM"),
        ("---i-------", "freezing rain from 10 AM", "Ice 10 AM"),
    ])
    func theSkyInWords(hours: String, text: String, line: String) {
        let briefing = Self.at(7.5, Self.facts(Self.sky(hours, from: 7)))
        #expect(briefing.sentence == "All as usual, \(text)" && briefing.line == line)
    }

    @Test func nobodyHearsOfRainInTheNightBeforeTheEvening() {
        let hours = Self.sky("------------------rrr", from: 7)  // from 1 AM on
        #expect(Self.at(15, Self.facts(hours)).line == "59° to 73°")
        #expect(Self.at(22.5, Self.facts(hours)).line == "Rain 1 AM")
    }

    @Test func theLineTellsWhatIsNearest() {
        var facts = Self.facts(Self.sky("-------rrr----t--", from: 7))
        facts.event = (Self.midnight + 9.5 * 60, "Dentist")
        #expect(Self.at(8, facts).line == "Rain 2 PM")
        #expect(Self.at(8.6, facts).line == "9:30 Dentist")
        // Over: the rain has gone, the thunder is near.
        #expect(Self.at(18.5, facts).line == "Storm 9 PM")
        // Tomorrow's entry is not today's.
        facts = Self.facts()
        facts.event = (Self.midnight + 1440 + 480, "Dentist")
        #expect(Self.at(18, facts).line == nil)
    }

    @Test(arguments: [(0.5, "", nil), (20, ", recovering until tomorrow", "Ready Wed"),
                      (50, ", recovering until Thursday", "Ready Thu")] as [(Double, String, String?)])
    func recoveryEndsWhenItIsOver(hours: Double, text: String, line: String?) {
        var facts = Self.facts()
        facts.recovered = Self.midnight + (8 + hours) * 60
        #expect(Self.at(8, facts).sentence == "All as usual\(text)" && Self.at(8, facts).line == line)
    }

    /// The made-up watch has slept as usual: its store gives what the rules need.
    @Test func theStoreKnowsTheMorning() throws {
        let watch = try SampleWatch(.morning, day: SampleWatch.pictureDay, folder: testFolder.appending(path: "briefing"))
        let facts = try watch.pages.briefing(now: watch.now)
        #expect(facts.woke != nil && facts.asleep != nil && facts.usualSleep != nil && !facts.vitals.isEmpty)
        #expect(Briefing(facts, now: watch.now, words: Self.words).sentence != nil)
    }
}
