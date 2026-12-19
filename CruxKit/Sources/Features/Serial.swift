/// Starts `work` once `previous` has finished, so saves and counts keep their order.
func after(_ previous: Task<Void, Never>?, _ work: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
    Task {
        await previous?.value
        await work()
    }
}
