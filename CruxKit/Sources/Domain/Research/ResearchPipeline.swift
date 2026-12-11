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

    public func run(_ request: ResearchRequest) async throws -> Program {
        var program = try await researcher.research(request)
        try ResearchGate.validate(program)
        program.sources = await verified(program.sources)
        let review = try await reviewer.review(program)
        return try ResearchGate.apply(review, to: program, for: request)
    }

    func verified(_ sources: [Source]) async -> [Source] {
        await withTaskGroup(of: (Int, Verification).self) { group in
            for (i, source) in sources.enumerated() {
                group.addTask { (i, await verifier.verify(source)) }
            }
            var result = sources
            for await (i, verification) in group { result[i].verification = verification }
            return result
        }
    }
}
