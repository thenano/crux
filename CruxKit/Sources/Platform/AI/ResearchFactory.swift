import Domain

/// Builds the research pipeline from the stored key. Nil without a key: the app offers handoff instead.
public enum ResearchFactory {
    public static func pipeline(
        keys: any KeyStore, http: any HTTPClient, onUsage: @escaping @Sendable (AIUsage) -> Void = { _ in }
    ) throws -> ResearchPipeline? {
        guard let key = try keys.load(), !key.isEmpty else { return nil }
        return pipeline(credential: .apiKey(key), http: http, onUsage: onUsage)
    }

    public static func pipeline(
        credential: Credential, http: any HTTPClient, onUsage: @escaping @Sendable (AIUsage) -> Void
    ) -> ResearchPipeline {
        let client = AnthropicClient(http: http, credential: credential, onUsage: onUsage)
        return ResearchPipeline(
            researcher: ClaudeResearcher(client: client), verifier: CrossrefVerifier(http: http),
            reviewer: ClaudeReviewer(client: client)
        )
    }
}
