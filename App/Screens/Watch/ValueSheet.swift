import SwiftUI
import WatchLink

/// Wheels for one value: a number, a duration, a time, a date or a height.
struct ValueSheet: View {
    var row: SettingsRow
    var done: (SettingsChange) -> Void

    /// The wheel's place for numbers and heights.
    @State private var index = 0
    /// Hours, minutes and seconds of a duration.
    @State private var parts = [0, 0, 0]
    /// A time of day or a date.
    @State private var date = Date.now
    @Environment(\.dismiss) private var dismiss

    init(row: SettingsRow, done: @escaping (SettingsChange) -> Void) {
        (self.row, self.done) = (row, done)
        switch row.control {
        case .wholeNumber(let number), .decimal(let number):
            var value: Double = number.least
            if let now: Double = number.value { value = now }
            _index = State(initialValue: number.index(of: value))
        case .duration(let span):
            _parts = State(initialValue: Self.parts(of: span))
        case .timeOfDay(let seconds, _):
            _date = State(initialValue: Self.time(seconds))
        case .date(let value, _, let latest):
            var shown: Date = Date.now
            if let day: Date = Self.day(value) { shown = day } else if let day: Date = Self.day(latest) { shown = day }
            _date = State(initialValue: shown)
        case .height(let height, let isImperial):
            var value: Int = 170
            if isImperial { value = 68 }
            if let height { value = height }
            _index = State(initialValue: value)
        default:
            break
        }
    }

    /// Hours, minutes and seconds.
    private static func parts(of span: SettingsSpan) -> [Int] {
        var seconds: Int = span.least
        if let now: Int = span.seconds { seconds = now }
        let hours: Int = seconds / 3600
        let minutes: Int = seconds / 60 % 60
        return [hours, minutes, seconds % 60]
    }

    private static func time(_ seconds: Int?) -> Date {
        var since: Int = 0
        if let seconds { since = seconds }
        let hour: Int = since / 3600 % 24
        let minute: Int = since / 60 % 60
        let parts = DateComponents(year: 2000, month: 1, day: 1, hour: hour, minute: minute)
        guard let time = calendar.date(from: parts) else { return Date.now }
        return time
    }

    var body: some View {
        NavigationStack {
            wheels
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(row.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { buttons }
        }
        .presentationDetents([.medium])
        .settles("wheel")
    }

    @ToolbarContentBuilder
    private var buttons: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Done", role: .confirm) { finish() } }
    }

    private func finish() {
        if let change { done(change) }
        dismiss()
    }

    // Cut small, with the types written out: in one piece Apple's compiler gives up on the wheels.

    @ViewBuilder
    private var wheels: some View {
        switch row.control {
        case .wholeNumber(let number), .decimal(let number):
            numberWheel(number)
        case .height(_, let isImperial):
            heightWheel(isImperial)
        case .duration(let span):
            durationWheels(span)
        case .timeOfDay(_, let is24Hour):
            timeWheel(is24Hour)
        case .date(_, let earliest, let latest):
            dayWheel(range(earliest, latest))
        default:
            EmptyView()
        }
    }

    private func numberWheel(_ number: SettingsNumber) -> some View {
        let places: ClosedRange<Int> = 0...number.index(of: number.most)
        return wheel($index, places) { place in number.written(number.value(at: place)) }
    }

    private func heightWheel(_ isImperial: Bool) -> some View {
        var heights: ClosedRange<Int> = 100...250
        if isImperial { heights = 36...96 }
        return wheel($index, heights) { height in Self.height(height, isImperial: isImperial) }
    }

    private static func height(_ height: Int, isImperial: Bool) -> String {
        guard isImperial else { return "\(height) cm" }
        let feet: Int = height / 12
        let inches: Int = height % 12
        return "\(feet)' \(inches)\""
    }

    private func durationWheels(_ span: SettingsSpan) -> some View {
        HStack(spacing: 0) {
            if span.most >= 3600 { hours(span) }
            if span.most >= 60 { minutes(span) }
            if span.step < 60 { seconds }
        }
    }

    private func hours(_ span: SettingsSpan) -> some View {
        let most: Int = span.most / 3600
        return wheel($parts[0], 0...most) { "\($0) h" }
    }

    private func minutes(_ span: SettingsSpan) -> some View {
        let most: Int = min(59, span.most / 60)
        return wheel($parts[1], 0...most) { "\($0) min" }
    }

    private var seconds: some View {
        wheel($parts[2], 0...59) { "\($0) s" }
    }

    private func timeWheel(_ is24Hour: Bool) -> some View {
        var name: String = "en_US"
        if is24Hour { name = "en_GB" }
        return DatePicker(row.title, selection: $date, displayedComponents: .hourAndMinute)
            .datePickerStyle(.wheel).labelsHidden()
            .environment(\.locale, Locale(identifier: name))
    }

    private func dayWheel(_ days: ClosedRange<Date>) -> some View {
        DatePicker(row.title, selection: $date, in: days, displayedComponents: .date)
            .datePickerStyle(.wheel).labelsHidden()
    }

    private func wheel(_ selection: Binding<Int>, _ values: ClosedRange<Int>,
                       name: @escaping (Int) -> String) -> some View {
        Picker(row.title, selection: selection) {
            ForEach(values, id: \.self) { Text(name($0)).tag($0) }
        }
        .pickerStyle(.wheel)
    }

    private var change: SettingsChange? {
        switch row.control {
        case .wholeNumber(let number):
            return .wholeNumber(Int(number.value(at: index).rounded()))
        case .decimal(let number):
            return .decimal(number.value(at: index))
        case .height:
            return .height(index)
        case .duration(let span):
            let seconds = parts[0] * 3600 + parts[1] * 60 + parts[2]
            return .duration(min(max(seconds, span.least), span.most))
        case .timeOfDay:
            return .timeOfDay(pickedSeconds)
        case .date:
            return .date(pickedDay)
        default:
            return nil
        }
    }

    /// Since midnight.
    private var pickedSeconds: Int {
        let hour: Int = Self.calendar.component(.hour, from: date)
        let minute: Int = Self.calendar.component(.minute, from: date)
        return hour * 3600 + minute * 60
    }

    private var pickedDay: SettingsDate {
        let year: Int = Self.calendar.component(.year, from: date)
        let month: Int = Self.calendar.component(.month, from: date)
        let day: Int = Self.calendar.component(.day, from: date)
        return SettingsDate(year: year, month: month, day: day)
    }

    private static let calendar = Calendar(identifier: .gregorian)

    private static func day(_ date: SettingsDate?) -> Date? {
        guard let date else { return nil }
        let parts = DateComponents(year: date.year, month: date.month, day: date.day, hour: 12)
        return calendar.date(from: parts)
    }

    private func range(_ earliest: SettingsDate?, _ latest: SettingsDate?) -> ClosedRange<Date> {
        var from: Date = Date.distantPast
        var to: Date = Date.distantFuture
        if let day: Date = Self.day(earliest) { from = day }
        if let day: Date = Self.day(latest) { to = day }
        return from...max(from, to)
    }
}

private extension SettingsNumber {
    func value(at index: Int) -> Double {
        let scale = pow(10, Double(digits))
        return (min(least + Double(index) * step, most) * scale).rounded() / scale
    }

    func index(of value: Double) -> Int {
        step > 0 ? max(0, Int(((min(value, most) - least) / step).rounded())) : 0
    }
}
