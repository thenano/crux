import Domain

/// Builds the research pipeline from the stored key. Nil without a key: the app offers handoff instead.
public enum ResearchFactory {
    public static func pipeline(keys: any KeyStore, http: any HTTPClient) throws -> ResearchPipeline? {
        guard let key = try keys.load(), !key.isEmpty else { return nil }
        let client = AnthropicClient(http: http, apiKey: key)
        return ResearchPipeline(
            researcher: ClaudeResearcher(client: client), verifier: CrossrefVerifier(http: http),
            reviewer: ClaudeReviewer(client: client)
        )
    }
}
