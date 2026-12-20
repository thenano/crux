/// Research → verify every source → independent review → gate. Result still needs the user's approval.
public struct ResearchPipeline: Sendable {
    let researcher: any Researcher
    let verifier: any SourceVerifier
    let reviewer: any SourceReviewer

    public init(researcher: any Researcher, verifier: any SourceVerifier, reviewer: any SourceReviewer) {
        self.researcher = researcher
        self.verifier = verifier
        self.reviewer = reviewer
    }

    public func run(_ request: ResearchRequest, progress: @escaping @Sendable (ResearchStep) -> Void = { _ in })
        async throws -> Program
    {
        var program = try await researcher.research(request, progress: progress)
        try ResearchGate.validate(program)
        program.sources = await Self.verified(program.sources, by: verifier, progress: progress)
        progress(.reviewing)
        let review = try await reviewer.review(program)
        return try ResearchGate.apply(review, to: program, for: request)
    }

    /// One at a time: registries rate-limit bursts.
    public static func verified(
        _ sources: [Source], by verifier: any SourceVerifier,
        progress: @Sendable (ResearchStep) -> Void = { _ in }
    ) async -> [Source] {
        var result = sources
        for i in result.indices {
            progress(.checking(done: i, of: result.count))
            result[i].verification = await verifier.verify(result[i])
        }
        return result
    }
}

/// The whole pipeline is itself a Researcher: what the app runs with a stored key.
extension ResearchPipeline: Researcher {
    public func research(_ request: ResearchRequest, progress: @escaping @Sendable (ResearchStep) -> Void)
        async throws -> Program
    {
        try await run(request, progress: progress)
    }
}
