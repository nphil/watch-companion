import BackgroundTasks

/// Has iOS start or wake the app now and then, which asks for the watch again should no request be open.
///
/// iOS drops that request when Bluetooth goes off, as in airplane mode, while the app is not in memory.
enum Awakening {
    private static let task = (Bundle.main.bundleIdentifier ?? "") + ".awakening"

    /// Has to be called before the launch ends.
    static func arrange() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: task, using: .main) { task in
            ask()
            // What the log still has to send goes inside this moment, which is there anyway.
            nonisolated(unsafe) let task = task
            let sending = Task { @MainActor in
                LinkModel.shared.wake()
                await Logs.shared.wakeEnds()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { sending.cancel() }
        }
        ask()
    }

    private static func ask() {
        let request = BGAppRefreshTaskRequest(identifier: task)
        request.earliestBeginDate = .now + 15 * 60
        BGTaskScheduler.shared.submitTaskRequest(request) { _ in }  // refused: iOS keeps it off in Settings
    }
}
