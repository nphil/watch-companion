import Faces
import Foundation
import JavaScriptCore
import UIKit

/// Where on the watch a chosen value stands, in its pixels.
struct FaceZone: Decodable, Hashable, Identifiable {
    var slot: String
    /// Can reach past the display: it is never moved, so that it stays around its value.
    var x, y, w, h: Double
    var round: Bool?
    var id: Self { self }
}

/// A face as the watch would show it: 176 x 176 pixels, clear where its case covers the display.
final class FacePicture: Sendable {
    static let size = 176
    let image: CGImage
    let zones: [FaceZone]

    init(image: CGImage, zones: [FaceZone]) { (self.image, self.zones) = (image, zones) }
}

/// Everything a picture depends on.
struct FaceOrder: Hashable {
    var design: FaceDesign
    var choices: FaceChoices
    var is12Hour: Bool
    /// On the watch's clock, since 1970.
    var minute: Int
    /// The painter's readings when it was ordered: newer ones make another picture.
    var data: Int
    /// What stands as `home1` and so on.
    var home: [FaceData.Home?]
    /// Another second city than the chosen one.
    var zone: FaceData.Zone?
}

/// Draws faces with the watch's own drawing rules, `Resources/Faces/face.js`, one after the other and off the main thread.
actor FacePainter {
    private var context: JSContext?
    private var data = "{}"
    private var kept: [FaceOrder: FacePicture] = [:]

    func take(_ data: FaceData) {
        self.data = data.source
        kept = [:]
    }

    /// Nil when nobody waits for it any more, or the design cannot be drawn.
    func picture(_ order: FaceOrder) -> FacePicture? {
        if let picture = kept[order] { return picture }
        guard !Task.isCancelled, let context = started(),
              let answer = context.objectForKeyedSubscript("paint")?.call(withArguments: [order.design.source, input(order)]),
              let pixels = Self.bytes(answer.objectForKeyedSubscript("pixels"), in: context),
              let image = Self.image(pixels) else { return nil }
        let words = answer.objectForKeyedSubscript("zones")?.toString() ?? "[]"
        let zones = (try? JSONDecoder().decode([FaceZone].self, from: Data(words.utf8))) ?? []
        let picture = FacePicture(image: image, zones: zones)
        // A minute's pictures, and the ones of the choices tried in it.
        if kept.count > 60 { kept = [:] }
        kept[order] = picture
        return picture
    }

    /// What each value would say now, by its word.
    func readings(_ words: [String], _ order: FaceOrder) -> [String: String] {
        guard let answer = started()?.objectForKeyedSubscript("tell")?.call(withArguments: [words, input(order)]),
              let lines = answer.toArray() as? [String], lines.count == words.count else { return [:] }
        return Dictionary(zip(words, lines)) { $1 }
    }

    private func started() -> JSContext? {
        if let context { return context }
        guard let context = JSContext() else { return nil }
        for name in ["atlas", "face"] {
            guard let file = Bundle.main.url(forResource: name, withExtension: "js"),
                  let code = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            context.evaluateScript(code)
        }
        context.evaluateScript(Self.glue)
        self.context = context
        return context
    }

    /// `paint` answers one byte a pixel: 0 dark, 1 light, 2 under the case.
    private static let glue = """
    var covered = null;
    function paint(design, input) {
      const size = 176, asked = JSON.parse(input);
      asked.fonts = FaceFonts;
      asked.data.home = asked.home;
      if (asked.zone) asked.data.zone = asked.zone;
      if (!covered) {
        covered = new Uint8Array(size * size);
        for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) if (FaceEngine.hidden(x, y)) covered[y * size + x] = 1;
      }
      const face = FaceEngine.render(JSON.parse(design), asked), pixels = new Uint8Array(size * size);
      for (let i = 0; i < pixels.length; i++) pixels[i] = covered[i] ? 2 : (face.bits[i] === 1) === face.black ? 1 : 0;
      return { pixels: pixels, zones: JSON.stringify(face.zones) };
    }
    function tell(words, input) {
      const asked = JSON.parse(input), minute = asked.moment.minute;
      const about = { data: asked.data, moment: asked.moment, h12: asked.choices.hours === 12,
                      day: minute >= asked.data.sunrise && minute < asked.data.sunset, raised: false, seconds: true };
      return words.map((word) => String(FaceEngine.value(word, about).line || ''));
    }
    """

    /// The engine's words for the choices and the moment. A slot's choice stands beside the settings: no slot is called
    /// like one.
    private func input(_ order: FaceOrder) -> String {
        struct Moment: Encodable { var minute, second, weekday, day, month, year, week: Int }
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        let date = Date(timeIntervalSince1970: Double(order.minute) * 60)
        let parts = calendar.dateComponents([.year, .month, .day, .weekday, .weekOfYear], from: date)
        let moment = Moment(minute: (order.minute % 1440 + 1440) % 1440, second: 0, weekday: (parts.weekday ?? 1) - 1,
                            day: parts.day ?? 1, month: parts.month ?? 1, year: parts.year ?? 2000, week: parts.weekOfYear ?? 1)
        var choices: [String: Any] = order.choices.slots
        choices["ground"] = order.choices.isBlack == true ? "black" : "white"
        choices["hours"] = order.is12Hour ? 12 : 24
        let written = (try? JSONSerialization.data(withJSONObject: choices)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        let time = (try? JSONEncoder().encode(moment)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        let home = (try? JSONEncoder().encode(order.home)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
        let zone = (try? JSONEncoder().encode(order.zone)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
        return "{\"choices\":\(written),\"data\":\(data),\"home\":\(home),\"zone\":\(zone),\"moment\":\(time),"
            + "\"state\":{\"raised\":false,\"away\":false}}"
    }

    private static func bytes(_ value: JSValue?, in context: JSContext) -> [UInt8]? {
        let count = FacePicture.size * FacePicture.size
        guard let value, let array = JSValueToObject(context.jsGlobalContextRef, value.jsValueRef, nil),
              JSObjectGetTypedArrayByteLength(context.jsGlobalContextRef, array, nil) == count,
              let bytes = JSObjectGetTypedArrayBytesPtr(context.jsGlobalContextRef, array, nil) else { return nil }
        return Array(UnsafeRawBufferPointer(start: bytes, count: count))
    }

    /// The display's own two colours: it reflects, so its white is grey and its black is not quite black.
    private static func image(_ pixels: [UInt8]) -> CGImage? {
        let colors: [[UInt8]] = [[15, 18, 21, 255], [214, 219, 205, 255], [0, 0, 0, 0]]
        var bytes: [UInt8] = []
        bytes.reserveCapacity(pixels.count * 4)
        for pixel in pixels { bytes += colors[Int(pixel)] }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: FacePicture.size, height: FacePicture.size, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: FacePicture.size * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
