import Foundation

/// One hour of the forecast that a watch fetched for itself.
public struct WeatherHour: Codable, Equatable, Sendable {
    /// The worse the later.
    public enum Sky: Int, Codable, Sendable { case dry, rain, snow, ice, storm }

    public var start: Date
    public var sky: Sky
    public var celsius: Double

    public init(start: Date, sky: Sky, celsius: Double) { (self.start, self.sky, self.celsius) = (start, sky, celsius) }
}
