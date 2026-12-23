// Stand-in for Apple's ImageIO: only what the app uses.
import Foundation
import UIKit

public typealias CFData = NSData
public typealias CFString = NSString
public typealias CFDictionary = NSDictionary
public final class CGImageSource {}

public var kCGImageSourceCreateThumbnailFromImageAlways: CFString { "always" }
public var kCGImageSourceThumbnailMaxPixelSize: CFString { "size" }
public var kCGImageSourceShouldCacheImmediately: CFString { "now" }

public func CGImageSourceCreateWithData(_ data: CFData, _ options: CFDictionary?) -> CGImageSource? { nil }
public func CGImageSourceCreateThumbnailAtIndex(_ source: CGImageSource, _ index: Int, _ options: CFDictionary?) -> CGImage? { nil }
