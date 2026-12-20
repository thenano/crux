/// Keeps user-started work alive when Crux leaves the foreground (Adapter: BGContinuedProcessingTask in the app, a
/// recorder in tests).
@MainActor public protocol Backgrounding {
    /// Shows `status()` in the system's progress until the job ends. `expired` runs if iOS stops the work early.
    func begin(
        title: String, status: @escaping @MainActor () -> BackgroundStatus, expired: @escaping @MainActor () -> Void
    ) -> any BackgroundJob
}

@MainActor public protocol BackgroundJob: AnyObject {
    func end(success: Bool)
}

public struct BackgroundStatus: Equatable, Sendable {
    /// 0 to 1.
    public var fraction: Double
    public var subtitle: String
}
