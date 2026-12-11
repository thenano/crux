import Domain

/// Model per pass. Research does the heavy reading; review is a separate, cheaper check.
public struct ResearchModels: Sendable {
    public var research: String
    public var review: String

    public init(research: String = AnthropicClient.defaultModel, review: String = AnthropicClient.defaultModel) {
        self.research = research
        self.review = review
    }
}

/// Builds the research pipeline from the stored key. Nil without a key: the app offers handoff instead.
public enum ResearchFactory {
    public static func pipeline(
        keys: any KeyStore, http: any HTTPClient, onUsage: @escaping @Sendable (AIUsage) -> Void = { _ in }
    ) throws -> ResearchPipeline? {
        guard let key = try keys.load(), !key.isEmpty else { return nil }
        return pipeline(credential: .apiKey(key), http: http, onUsage: onUsage)
    }

    public static func pipeline(
        credential: Credential, http: any HTTPClient, models: ResearchModels = .init(),
        onUsage: @escaping @Sendable (AIUsage) -> Void
    ) -> ResearchPipeline {
        func client(_ model: String) -> AnthropicClient {
            AnthropicClient(http: http, credential: credential, model: model, onUsage: onUsage)
        }
        return ResearchPipeline(
            researcher: ClaudeResearcher(client: client(models.research)), verifier: CrossrefVerifier(http: http),
            reviewer: ClaudeReviewer(client: client(models.review))
        )
    }
}
