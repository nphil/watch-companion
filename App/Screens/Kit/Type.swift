import SwiftUI

extension Font {
    /// Manrope, for titles and big figures. It grows with the text size like the system style it stands in for.
    static func head(_ size: CGFloat, _ weight: Weight = .semibold, like style: TextStyle = .title2) -> Font {
        .custom(weight == .semibold ? "Manrope-SemiBold" : "Manrope-Medium", size: size, relativeTo: style)
    }

    /// Manrope where the space is fixed: inside the ring.
    static func figure(_ size: CGFloat, _ weight: Weight = .medium) -> Font {
        .custom(weight == .semibold ? "Manrope-SemiBold" : "Manrope-Medium", fixedSize: size)
    }
}

extension View {
    /// Titles grow to 135 %, then stop.
    func titleSize() -> some View { dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
    /// What sits in a fixed place grows a little.
    func fixedPlaceSize() -> some View { dynamicTypeSize(...DynamicTypeSize.xLarge) }
}

extension Animation {
    static let settle = Animation.spring(response: 0.38, dampingFraction: 1)
    static let page = Animation.spring(response: 0.45, dampingFraction: 0.92)
}
