@_exported import Foundation

open class BGTask: NSObject {
    open var expirationHandler: (() -> Void)?
    open func setTaskCompleted(success: Bool) {}
}
open class BGTaskRequest: NSObject { open var earliestBeginDate: Date? }
open class BGAppRefreshTaskRequest: BGTaskRequest { public init(identifier: String) {} }
open class BGContinuedProcessingTask: BGTask { open var progress: Progress { Progress(totalUnitCount: 1) } }
open class BGContinuedProcessingTaskRequest: BGTaskRequest {
    public enum SubmissionStrategy { case fail, queue }
    public init(identifier: String, title: String, subtitle: String) {}
    open var strategy = SubmissionStrategy.queue
}
open class BGTaskScheduler: NSObject, @unchecked Sendable {
    public class var shared: BGTaskScheduler { BGTaskScheduler() }
    @discardableResult open func register(forTaskWithIdentifier identifier: String, using queue: DispatchQueue?,
                                          launchHandler: @escaping (BGTask) -> Void) -> Bool { true }
    open func submitTaskRequest(_ taskRequest: BGTaskRequest, completionHandler: @escaping @Sendable ((any Error)?) -> Void) {}
}
