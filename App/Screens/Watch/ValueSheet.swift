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
            _index = State(initialValue: number.index(of: number.value ?? number.least))
        case .duration(let span):
            let seconds = span.seconds ?? span.least
            _parts = State(initialValue: [seconds / 3600, seconds / 60 % 60, seconds % 60])
        case .timeOfDay(let seconds, _):
            let time = DateComponents(year: 2000, month: 1, day: 1, hour: (seconds ?? 0) / 3600 % 24,
                                      minute: (seconds ?? 0) / 60 % 60)
            _date = State(initialValue: Self.calendar.date(from: time) ?? .now)
        case .date(let value, _, let latest):
            _date = State(initialValue: Self.day(value ?? latest) ?? .now)
        case .height(let height, let isImperial):
            _index = State(initialValue: height ?? (isImperial ? 68 : 170))
        default:
            break
        }
    }

    var body: some View {
        NavigationStack {
            wheels
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(row.title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", role: .confirm) {
                            if let change { done(change) }
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium])
    }

    @ViewBuilder
    private var wheels: some View {
        switch row.control {
        case .wholeNumber(let number), .decimal(let number):
            wheel($index, 0...number.index(of: number.most)) { number.written(number.value(at: $0)) }
        case .height(_, let isImperial):
            wheel($index, isImperial ? 36...96 : 100...250) { isImperial ? "\($0 / 12)' \($0 % 12)\"" : "\($0) cm" }
        case .duration(let span):
            HStack(spacing: 0) {
                if span.most >= 3600 { wheel($parts[0], 0...span.most / 3600) { "\($0) h" } }
                if span.most >= 60 { wheel($parts[1], 0...min(59, span.most / 60)) { "\($0) min" } }
                if span.step < 60 { wheel($parts[2], 0...59) { "\($0) s" } }
            }
        case .timeOfDay(_, let is24Hour):
            DatePicker(row.title, selection: $date, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).labelsHidden()
                .environment(\.locale, Locale(identifier: is24Hour ? "en_GB" : "en_US"))
        case .date(_, let earliest, let latest):
            DatePicker(row.title, selection: $date, in: range(earliest, latest), displayedComponents: .date)
                .datePickerStyle(.wheel).labelsHidden()
        default:
            EmptyView()
        }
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
            let time = Self.calendar.dateComponents([.hour, .minute], from: date)
            return .timeOfDay((time.hour ?? 0) * 3600 + (time.minute ?? 0) * 60)
        case .date:
            let day = Self.calendar.dateComponents([.year, .month, .day], from: date)
            return .date(SettingsDate(year: day.year ?? 0, month: day.month ?? 1, day: day.day ?? 1))
        default:
            return nil
        }
    }

    private static let calendar = Calendar(identifier: .gregorian)

    private static func day(_ date: SettingsDate?) -> Date? {
        date.flatMap { calendar.date(from: DateComponents(year: $0.year, month: $0.month, day: $0.day, hour: 12)) }
    }

    private func range(_ earliest: SettingsDate?, _ latest: SettingsDate?) -> ClosedRange<Date> {
        let from = Self.day(earliest) ?? .distantPast, to = Self.day(latest) ?? .distantFuture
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
