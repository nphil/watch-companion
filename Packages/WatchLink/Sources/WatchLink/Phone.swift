/// What the watch learns about the phone.
public struct Phone: Equatable, Sendable {
    public var name: String
    public var maker: String
    public var model: String
    public var locale: String

    public init(name: String, maker: String, model: String, locale: String) {
        self.name = name
        self.maker = maker
        self.model = model
        self.locale = locale
    }
}
