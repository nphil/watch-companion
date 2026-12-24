/// The watch names the pictures of its controls only by number: the system's symbol that stands for each, where one
/// fits. The numbers and what they are were read off the watch.
enum ControlSymbols {
    /// The picture set of the controls.
    private static let set = 4

    private static let symbols: [Int: String] = [
        0: "power", 1: "lock", 2: "moon", 3: "iphone.radiowaves.left.and.right", 4: "music.note",
        6: "mappin.and.ellipse", 7: "arrow.triangle.2.circlepath", 8: "phone", 10: "clock.badge.checkmark",
        11: "flashlight.on.fill", 12: "alarm", 13: "stopwatch", 14: "timer", 15: "sun.max", 16: "creditcard",
        17: "mountain.2", 18: "barometer", 19: "safari", 24: "sos", 25: "heart", 26: "globe", 27: "sunrise",
        31: "moonphase.waxing.crescent", 33: "battery.50percent", 38: "bell", 52: "bed.double", 53: "drop",
        54: "clock", 57: "scope", 61: "gearshape", 62: "light.beacon.max", 63: "cloud.sun",
        66: "square.and.arrow.up", 67: "gauge.with.dots.needle.50percent", 68: "calendar",
        69: "clock.arrow.circlepath", 71: "message",
    ]

    /// `picture`: 1 the set, 2 the picture in it.
    static func symbol(_ picture: Fields?) -> String? {
        guard let picture, picture.integer(1) == set, let number = picture.integer(2) else { return nil }
        return symbols[number]
    }
}
