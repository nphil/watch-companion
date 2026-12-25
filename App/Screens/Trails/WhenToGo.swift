import AppCore
import EventKit
import EventKitUI
import MapKit
import Outland
import ScreenData
import SwiftUI

/// When to walk a way: the days ahead, and on one of them a bar as long as the walk that a finger moves through the
/// hours. It stands where the weather is best, until somebody moves it.
struct WhenToGo: View {
    var book: Book
    var name: String
    /// Where it begins.
    var place: MapPlace
    /// Seconds of walking.
    var length: Double
    /// On this iPhone's clock: not a journey away.
    var isNear: Bool

    @State private var weather: WalkWeather
    @State private var isAdding = false
    @State private var warning: Forecast.Warning?

    init(book: Book, name: String, place: MapPlace, length: Double, isNear: Bool) {
        (self.book, self.name, self.place, self.length, self.isNear) = (book, name, place, length, isNear)
        _weather = State(initialValue: WalkWeather(source: book.forecasts, now: { book.date }))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let day = weather.day, let start = weather.start {
                VStack(spacing: 14) {
                    SectionTitle("When to go").padding(.bottom, -14)
                    warnings
                    days
                    DayGraph(weather: weather, day: day, start: start, words: book.words)
                    if !book.isSample { adding }
                    Text("National Weather Service").font(.footnote).foregroundStyle(Color.ink3)
                }
                .transition(.opacity)
            } else if weather.isMissing, isNear, let sunset {
                Card { Row("sunset", "Sunset", sunset) }.padding(.top, 12)
            }
        }
        .animation(.easeOut(duration: 0.25), value: weather.days.isEmpty)
        .task(id: Wanted(place: place, length: length)) { await weather.load(at: place, length: length) }
        .sensoryFeedback(.selection, trigger: weather.chosen)
        .settles("trailweather", when: !weather.days.isEmpty)
        .sheet(isPresented: $isAdding) {
            if let start = weather.start {
                AddToCalendar(title: name, start: start, end: start + length, zone: weather.zone, place: place) { isAdding = false }
                    .ignoresSafeArea()
            }
        }
        .sheet(item: $warning) { WarningPage(warning: $0, weather: weather, words: book.words) }
    }

    private struct Wanted: Equatable {
        var place: MapPlace
        var length: Double
    }

    /// Where no weather is known. Today's, on this iPhone's clock.
    private var sunset: String? {
        let place = Place(latitude: place.latitude, longitude: place.longitude)
        return Sun.daylight(day: book.today, at: place, offset: TimeZone.current.secondsFromGMT()).map { book.words.time($0.set) }
    }

    @ViewBuilder
    private var warnings: some View {
        let list: [Forecast.Warning] = Array((weather.forecast?.warnings ?? []).prefix(3))
        if !list.isEmpty {
            Card {
                ForEach(list) { item in
                    Button { warning = item } label: {
                        Row(symbol: Image(systemName: "exclamationmark.triangle.fill"), title: item.title, isLink: true) {
                            Text("Until \(until(item))").foregroundStyle(Color.ink2)
                        }
                        .symbolRenderingMode(.monochrome).tint(item.isSevere ? .bad : .hard)
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }

    private func until(_ warning: Forecast.Warning) -> String {
        let minute: Double = weather.minute(warning.until), day: Int = Clock.day(of: minute)
        let hour: String = book.words.time(minute)
        return day == Clock.day(of: weather.minute(book.date)) ? hour : "\(book.words.shortWeekday(day)) \(hour)"
    }

    // MARK: Days

    private var days: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(weather.days.indices, id: \.self) { i in
                    Button { weather.chosen = i } label: { chip(i) }.buttonStyle(PressStyle())
                        .accessibilityAddTraits(i == weather.chosen ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden).padding(.horizontal, -16)
    }

    private func chip(_ i: Int) -> some View {
        let day: WalkDay = weather.days[i], isOn: Bool = i == weather.chosen
        let there: WalkDay.Weather? = weather.starts[i].flatMap(day.weather)
        let number: Int = Clock.day(of: weather.minute(day.light.lowerBound))
        let isToday: Bool = number == Clock.day(of: weather.minute(book.date))
        return VStack(spacing: 5) {
            Text(isToday ? "Today" : book.words.shortWeekday(number)).font(.system(.footnote, weight: .semibold))
                .foregroundStyle(isOn ? Color.ink : Color.ink2)
            SkySign(sky: there?.sky ?? .cloudy).font(.system(size: 20)).frame(height: 24)
            Text(there.map { book.words.temperature($0.celsius.upperBound) } ?? " ")
                .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Color.ink).monospacedDigit()
        }
        .padding(.horizontal, 8).frame(minWidth: 62, minHeight: 84)
        .background(isOn ? Color.accent.opacity(0.24) : Color.ink.opacity(0.05), in: .rect(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var adding: some View {
        Button { isAdding = true } label: {
            Label("Add to Calendar", systemImage: "calendar.badge.plus").font(.system(.body, weight: .semibold))
                .foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: 50).background(Color.ink.opacity(0.07), in: .capsule)
        }
        .buttonStyle(PressStyle()).titleSize()
    }
}

/// One day from before sunrise to after sunset: temperature as a line, the chance of rain as bars, and the walk as a bar
/// of its own length that a finger moves.
private struct DayGraph: View {
    var weather: WalkWeather
    var day: WalkDay
    var start: Date
    var words: Words

    /// How far the finger moved it, in points, before it falls into its place.
    @State private var grabbed: (x: CGFloat, start: Date)?
    @State private var free: Date?
    @State private var clicks = Clicks.night

    private static let height = 118.0

    var body: some View {
        VStack(spacing: 10) {
            caption
            GeometryReader { space in
                let width: CGFloat = max(space.size.width, 1)
                VStack(spacing: 8) {
                    ZStack(alignment: .topLeading) {
                        DayPicture(day: day, words: words).equatable()
                        walk(width)
                    }
                    .frame(height: Self.height).contentShape(.rect)
                    .gesture(Scrub(move: { drag($0.x, width) }, end: letGo))
                    .onTapGesture { place in
                        let middle: Date = date(place.x, width) - day.length / 2
                        withAnimation(.settle) { weather.setOff(at: day.start(near: middle)) }
                    }
                    // Below the edges of the light.
                    HStack {
                        sun("sunrise", day.light.lowerBound)
                        Spacer()
                        sun("sunset", day.light.upperBound)
                    }
                    .padding(.horizontal, WalkDay.margin / span * width)
                }
            }
            .frame(height: Self.height + 26)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Start").accessibilityValue("\(times), \(there.map(spoken) ?? "")")
        .accessibilityAdjustableAction { direction in
            weather.setOff(at: day.start(near: start + (direction == .increment ? 2 : -2) * WalkDay.step))
        }
    }

    // MARK: Words

    private var there: WalkDay.Weather? { day.weather(from: start) }
    private var times: String {
        "\(words.time(weather.minute(start))) to \(words.time(weather.minute(start + day.length)))"
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(times).font(.head(20)).foregroundStyle(Color.ink).monospacedDigit().contentTransition(.identity)
            HStack(spacing: 14) {
                if let there {
                    HStack(spacing: 5) {
                        SkySign(sky: there.sky)
                        Text(words.temperatures(there.celsius))
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "drop.fill").imageScale(.small).foregroundStyle(Color.energy).accessibilityLabel("Rain")
                        Text("\(Int((there.wet * 100).rounded()))%")
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "wind").imageScale(.small).accessibilityLabel("Wind")
                        Text(words.wind(there.wind))
                    }
                }
            }
            .foregroundStyle(Color.ink2).font(.subheadline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            HStack(spacing: 5) {
                Image(systemName: "sunset").imageScale(.small)
                Text(light)
            }
            .foregroundStyle(isLate ? Color.sun : Color.ink2).font(.subheadline).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading).titleSize()
    }

    private var left: Double { day.light.upperBound.timeIntervalSince(start + day.length) / 60 }
    private var isLate: Bool { left < 0 }
    private var light: String { "\(words.length(abs(left))) \(isLate ? "after" : "before") sunset" }

    private func spoken(_ there: WalkDay.Weather) -> String {
        "\(words.temperatures(there.celsius)), rain \(Int((there.wet * 100).rounded())) percent, \(light)"
    }

    private func sun(_ symbol: String, _ date: Date) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).imageScale(.small)
            Text(words.time(weather.minute(date)))
        }
        .font(.system(size: 13)).foregroundStyle(Color.ink2).monospacedDigit().fixedPlaceSize()
    }

    // MARK: The finger

    private var span: Double { day.span.upperBound.timeIntervalSince(day.span.lowerBound) }
    private func x(_ date: Date, _ width: CGFloat) -> CGFloat { date.timeIntervalSince(day.span.lowerBound) / span * width }
    private func date(_ x: CGFloat, _ width: CGFloat) -> Date { day.span.lowerBound + Double(x / width) * span }

    private func walk(_ width: CGFloat) -> some View {
        let from: CGFloat = x(free ?? start, width), long: CGFloat = min(day.length / span, 1) * width
        return RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.accent.opacity(free == nil ? 0.26 : 0.34))
            .overlay(alignment: .top) {
                Image(systemName: "figure.hiking").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.accent)
                    .padding(.top, 8)
            }
            .overlay(alignment: .leading) { grip }.overlay(alignment: .trailing) { grip }
            .frame(width: max(long, 28), height: Self.height).offset(x: min(from, width - max(long, 28)))
            .animation(free == nil ? .settle : nil, value: start)
    }

    private var grip: some View {
        Capsule().fill(Color.accent.opacity(0.8)).frame(width: 3, height: 22).padding(.horizontal, 4)
    }

    /// It moves as the finger does, and tells the quarter of an hour it would fall into.
    private func drag(_ x: CGFloat, _ width: CGFloat) {
        guard let grabbed else {
            grabbed = (x, start)
            clicks = .night
            return Clicker.shared.wake()
        }
        let wanted: Date = grabbed.start + Double((x - grabbed.x) / width) * span
        free = min(max(wanted, day.starts.lowerBound), day.starts.upperBound)
        let next: Date = day.start(near: wanted)
        guard next != start else { return }
        // A step a quarter of an hour, harder at the full hour, and a stop at both ends of the day.
        let isEnd: Bool = next == day.starts.lowerBound || next == day.starts.upperBound
        let isHour: Bool = weather.minute(next).truncatingRemainder(dividingBy: 60) == 0
        Clicker.shared.play(isEnd ? .end : isHour ? .mark : .step)
        weather.setOff(at: next)
    }

    private func letGo() {
        grabbed = nil
        withAnimation(.settle) { free = nil }
    }
}

/// What does not change while the walk moves through it.
private struct DayPicture: View, Equatable {
    var day: WalkDay
    var words: Words

    nonisolated static func == (a: Self, b: Self) -> Bool { a.day == b.day }

    var body: some View {
        Canvas { context, size in
            let from: Date = day.span.lowerBound, span: Double = day.span.upperBound.timeIntervalSince(from)
            func x(_ date: Date) -> CGFloat { date.timeIntervalSince(from) / span * size.width }
            // The light.
            let light = CGRect(x: x(day.light.lowerBound), y: 0, width: x(day.light.upperBound) - x(day.light.lowerBound), height: size.height)
            context.fill(Path(roundedRect: light, cornerRadius: 14, style: .continuous), with: .color(.sun.opacity(0.09)))
            context.clip(to: Path(CGRect(origin: .zero, size: size)))
            // The rain, from the ground up.
            for hour in day.hours where hour.wet >= 0.05 {
                let left: CGFloat = max(x(hour.start), 0), right: CGFloat = min(x(hour.end), size.width)
                guard right - left > 3 else { continue }
                let tall: CGFloat = max(hour.wet * 52, 3)
                let bar = CGRect(x: left + 1.5, y: size.height - tall, width: right - left - 3, height: tall)
                context.fill(Path(roundedRect: bar, cornerRadius: 3, style: .continuous), with: .color(.energy.opacity(0.5)))
            }
            line(context, size, x)
        }
        .accessibilityHidden(true)
    }

    /// The temperature, softly from hour to hour, with its lowest and its highest written at it.
    private func line(_ context: GraphicsContext, _ size: CGSize, _ x: (Date) -> CGFloat) {
        let seen: [Forecast.Hour] = day.hours.filter { day.span.contains($0.start + 1800) }
        guard let low: Double = seen.map(\.celsius).min(), let high: Double = seen.map(\.celsius).max() else { return }
        let span: Double = max(high - low, 4)
        let places: [CGPoint] = day.hours.map { hour in
            CGPoint(x: x(hour.start + 1800), y: 66 - (hour.celsius - low) / span * 34)
        }
        guard places.count > 1 else { return }
        var path = Path()
        path.move(to: places[0])
        for i in 1..<places.count {
            let middle: CGFloat = (places[i - 1].x + places[i].x) / 2
            path.addCurve(to: places[i], control1: CGPoint(x: middle, y: places[i - 1].y), control2: CGPoint(x: middle, y: places[i].y))
        }
        context.stroke(path, with: .color(.sun), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        for value in [high, low] {
            guard let hour: Forecast.Hour = seen.first(where: { $0.celsius == value }),
                  let i: Int = day.hours.firstIndex(of: hour) else { continue }
            let text = Text(words.temperature(value)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink2)
            let at = CGPoint(x: min(max(places[i].x, 14), size.width - 14), y: places[i].y + (value == high ? -13 : 14))
            context.draw(text, at: at)
            if high - low < 1 { break }
        }
    }
}

/// The sky in one sign: clouds quiet, the sun gold, rain and snow in the colour of water.
struct SkySign: View {
    var sky: Forecast.Sky

    var body: some View {
        let (name, first, second): (String, Color, Color) = switch sky {
        case .clear: ("sun.max.fill", .sun, .sun)
        case .someClouds: ("cloud.sun.fill", .ink3, .sun)
        case .cloudy: ("cloud.fill", .ink3, .ink3)
        case .wind: ("wind", .ink2, .ink2)
        case .fog: ("cloud.fog.fill", .ink3, .ink3)
        case .rain: ("cloud.rain.fill", .ink3, .energy)
        case .snow: ("cloud.snow.fill", .ink3, .energy)
        case .ice: ("cloud.sleet.fill", .ink3, .energy)
        case .storm: ("cloud.bolt.rain.fill", .ink3, .sun)
        }
        Image(systemName: name).symbolRenderingMode(.palette).foregroundStyle(first, second).accessibilityLabel(title)
    }

    private var title: String {
        switch sky {
        case .clear: "Clear"
        case .someClouds: "Partly cloudy"
        case .cloudy: "Cloudy"
        case .wind: "Windy"
        case .fog: "Fog"
        case .rain: "Rain"
        case .snow: "Snow"
        case .ice: "Ice"
        case .storm: "Thunderstorm"
        }
    }
}

/// A warning in the weather service's own words.
private struct WarningPage: View {
    var warning: Forecast.Warning
    var weather: WalkWeather
    var words: Words
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(warning.text).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled).padding(20)
            }
            .background(Color.ground)
            .navigationTitle(warning.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// iOS's own page for a new event: it needs no permission, and nothing is kept unless the person says so.
private struct AddToCalendar: UIViewControllerRepresentable {
    var title: String
    var start: Date
    var end: Date
    var zone: TimeZone
    var place: MapPlace
    var done: () -> Void

    func makeCoordinator() -> Listener { Listener(done) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore(), event = EKEvent(eventStore: store)
        (event.title, event.startDate, event.endDate, event.timeZone) = (title, start, end, zone)
        let spot = EKStructuredLocation(title: title)
        spot.geoLocation = CLLocation(latitude: place.latitude, longitude: place.longitude)
        event.structuredLocation = spot
        let page = EKEventEditViewController()
        (page.eventStore, page.event) = (store, event)
        page.editViewDelegate = context.coordinator
        return page
    }

    func updateUIViewController(_: EKEventEditViewController, context: Context) {}

    final class Listener: NSObject, EKEventEditViewDelegate {
        private let done: () -> Void
        init(_ done: @escaping () -> Void) { self.done = done }
        func eventEditViewController(_: EKEventEditViewController, didCompleteWith _: EKEventEditViewAction) { done() }
    }
}
