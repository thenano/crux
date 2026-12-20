import Domain
import Foundation

/// Plan feedback on Claude with the user's key: the plan in brief (pain work only when included), its reply through
/// the same decode and gate as the Claude app's. A small, cheap model: it only maps words to edits.
public struct ClaudeAdvisor: PlanAdvisor {
    public static let model = "claude-haiku-5-5"

    let client: AnthropicClient

    public init(client: AnthropicClient) {
        self.client = client
    }

    /// Nil without a stored key.
    public static func make(
        keys: any KeyStore, http: any HTTPClient, onUsage: @escaping @Sendable (AIUsage) -> Void = { _ in }
    ) throws -> ClaudeAdvisor? {
        guard let key = try keys.load(), !key.isEmpty else { return nil }
        return ClaudeAdvisor(
            client: AnthropicClient(http: http, credential: .apiKey(key), model: model, onUsage: onUsage))
    }

    public var isAvailable: Bool { true }

    public func advise(_ feedback: String, context: PlanContext) async throws -> PlanAdvice {
        let reply = try await client.reply(
            system: "You turn a climber's feedback into edits for their training plan. Reply with JSON only.",
            prompt: PlanAdvice.prompt(feedback: feedback, context: context))
        return try PlanAdvice.decode(reply, context: context)
    }
}
