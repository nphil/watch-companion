import BackgroundTasks
import Foundation

/// Lets a long job that somebody started go on when the app is left, with iOS showing how far it is. Where iOS does
/// not take it, it has the moments iOS gives, and goes on when the app is back.
@MainActor
enum LongJob {
    private static let identifier = (Bundle.main.bundleIdentifier ?? "") + ".history"
    private static var isRegistered = false
    private static var job: Task<Void, Never>?
    private static var shown: BGContinuedProcessingTask?
    private static var share = 0.0

    /// Returns when `job` has ended. iOS ending it early, and the person ending it there, cancel it.
    static func follow(_ job: Task<Void, Never>, title: String) async {
        register()
        (self.job, share) = (job, 0)
        defer { (self.job, shown) = (nil, nil) }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: title, subtitle: "")
        // Waiting in line would leave the job without time meanwhile.
        request.strategy = .fail
        let isTaken = await withCheckedContinuation { (answer: CheckedContinuation<Bool, Never>) in
            BGTaskScheduler.shared.submitTaskRequest(request) { answer.resume(returning: $0 == nil) }
        }
        if isTaken {
            await job.value
        } else {
            await withBackgroundTime("history") {
                await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
            }
        }
    }

    /// How much is done, 0 to 1.
    static func show(_ share: Double) {
        self.share = share
        shown?.progress.completedUnitCount = Int64(share * 1000)
    }

    private static func register() {
        guard !isRegistered else { return }
        isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            nonisolated(unsafe) let task = task
            MainActor.assumeIsolated {
                guard let task = task as? BGContinuedProcessingTask, let job else {
                    return task.setTaskCompleted(success: false)
                }
                shown = task
                task.progress.totalUnitCount = 1000
                show(share)
                task.expirationHandler = { job.cancel() }
                Task {
                    await job.value
                    task.setTaskCompleted(success: !job.isCancelled)
                }
            }
        }
    }
}
