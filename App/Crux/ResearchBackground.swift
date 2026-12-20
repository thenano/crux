import BackgroundTasks
import Features
import os

/// Keeps research running when Crux leaves the foreground, with iOS's own progress (System adapter over
/// BGContinuedProcessingTask). Each run registers a fresh identifier under the Info.plist's `research.*`.
@MainActor final class ResearchBackground: Backgrounding {
    nonisolated static let log = Logger(subsystem: "Crux", category: "ai")
    let prefix: String

    init(bundleID: String) {
        prefix = "\(bundleID).research"
    }

    func begin(
        title: String, status: @escaping @MainActor () -> BackgroundStatus, expired: @escaping @MainActor () -> Void
    ) -> any BackgroundJob {
        let job = ResearchJob(status: status, expired: expired)
        let id = "\(prefix).\(UUID().uuidString)"
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            MainActor.assumeIsolated { job.attach(task) }
        }
        guard registered else {
            Self.log.error("Research background task not registered")
            return job
        }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: status().subtitle)
        request.strategy = .fail
        Task.detached {
            do {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            } catch {
                Self.log.error("Research background task refused: \(String(describing: error), privacy: .private)")
            }
        }
        return job
    }
}

/// One run's task: refreshed every two seconds so iOS never sees it stall.
@MainActor final class ResearchJob: BackgroundJob {
    static let units: Int64 = 1000
    let status: @MainActor () -> BackgroundStatus
    let expired: @MainActor () -> Void
    var task: BGContinuedProcessingTask?
    var ticking: Task<Void, Never>?
    /// Set if the run ended before iOS launched the task.
    var ended: Bool?

    init(status: @escaping @MainActor () -> BackgroundStatus, expired: @escaping @MainActor () -> Void) {
        self.status = status
        self.expired = expired
    }

    func attach(_ launched: BGTask) {
        guard let launched = launched as? BGContinuedProcessingTask else { return }
        if let ended {
            launched.setTaskCompleted(success: ended)
            return
        }
        task = launched
        launched.progress.totalUnitCount = Self.units
        launched.expirationHandler = { [weak self] in
            Task { @MainActor in
                self?.expired()
            }
        }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func refresh() {
        guard let task else { return }
        let now = status()
        task.progress.completedUnitCount = Int64(now.fraction * Double(Self.units))
        task.updateTitle(task.title, subtitle: now.subtitle)
    }

    func end(success: Bool) {
        ended = success
        ticking?.cancel()
        guard let task else { return }
        if success { task.progress.completedUnitCount = Self.units }
        task.setTaskCompleted(success: success)
        self.task = nil
    }
}
