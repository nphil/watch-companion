// Only what the app uses.
@_exported import Foundation

public final class MetricManager: Sendable {
    public init() {}
    public var diagnosticReports: AsyncStream<DiagnosticReport> { AsyncStream { $0.finish() } }
}

public struct DiagnosticReport: Codable, Sendable {
    public struct Environment: Codable, Sendable { public var applicationBuildVersion: String }
    public var result: DiagnosticResult
    public var environment: Environment
    public var timeRange: DateInterval
}

public enum DiagnosticResult: Codable, Sendable {
    case crash(CrashDiagnostic), hang(HangDiagnostic), memoryException(MemoryExceptionDiagnostic), cpuException(CPUExceptionDiagnostic)
    case other
}

public struct CrashDiagnostic: Codable, Sendable {
    public struct Reason: Codable, Sendable { public var rawValue: String }
    public struct Exception: Codable, Sendable { public var exceptionName, formatString: String }
    public var terminationCategory, terminationReason: Reason?
    public var exceptionType, signal, exceptionCode: Int?
    public var exceptionReason: Exception?
    public var callStackTree: CallStackTree
}

public struct HangDiagnostic: Codable, Sendable {
    public var hangDuration: Measurement<UnitDuration>
    public var callStackTree: CallStackTree
}

public struct MemoryExceptionDiagnostic: Codable, Sendable { public var callStackTree: CallStackTree }

public struct CPUExceptionDiagnostic: Codable, Sendable {
    public var totalCPUTime: Measurement<UnitDuration>
    public var callStackTree: CallStackTree
}

public struct CallStackTree: Codable, Sendable {
    public struct Thread: Codable, Sendable {
        public var threadAttributed: Bool?
        public var rootFrames: [Frame]
    }
    public struct Frame: Codable, Sendable {
        public var offsetIntoBinaryTextSegment: UInt64?
        public var subFrames: [Frame]
        public func binaryName(from tree: CallStackTree) -> String? { nil }
    }
    public var callStackThreads: [Thread]
}
