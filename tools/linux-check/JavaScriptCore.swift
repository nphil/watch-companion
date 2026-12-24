@_exported import Foundation

public typealias JSContextRef = OpaquePointer
public typealias JSValueRef = OpaquePointer
public typealias JSObjectRef = OpaquePointer

open class JSContext {
    public init!() {}
    public var jsGlobalContextRef: JSContextRef! { nil }
    @discardableResult open func evaluateScript(_ script: String!) -> JSValue! { nil }
    open func objectForKeyedSubscript(_ key: Any!) -> JSValue! { nil }
}

open class JSValue: NSObject {
    public var jsValueRef: JSValueRef! { nil }
    open func objectForKeyedSubscript(_ key: Any!) -> JSValue! { nil }
    @discardableResult open func call(withArguments arguments: [Any]!) -> JSValue! { nil }
    open func toString() -> String! { nil }
    open func toArray() -> [Any]! { nil }
}

public func JSValueToObject(_ context: JSContextRef!, _ value: JSValueRef!, _ exception: UnsafeMutablePointer<JSValueRef?>?) -> JSObjectRef! { nil }
public func JSObjectGetTypedArrayByteLength(_ context: JSContextRef!, _ object: JSObjectRef!, _ exception: UnsafeMutablePointer<JSValueRef?>?) -> Int { 0 }
public func JSObjectGetTypedArrayBytesPtr(_ context: JSContextRef!, _ object: JSObjectRef!, _ exception: UnsafeMutablePointer<JSValueRef?>?) -> UnsafeMutableRawPointer! { nil }
