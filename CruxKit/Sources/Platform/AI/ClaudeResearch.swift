import Domain
import Foundation

/// Research pass over the Messages API (BYO key).
public struct ClaudeResearcher: Researcher {
    let client: AnthropicClient
    let makeID: @Sendable () -> UUID

    public init(client: AnthropicClient, makeID: @escaping @Sendable () -> UUID = UUID.init) {
        self.client = client
        self.makeID = makeID
    }

    public func research(_ request: ResearchRequest) async throws -> Program {
        let data = try await client.answer(
            system: Prompts.research, prompt: try Prompts.research(request), schema: try .parse(Schemas.program)
        )
        return try JSONResource.decode(ProgramDraft.self, from: data).program(id: makeID())
    }
}

/// Review pass: a separate request that only sees the claims and sources.
public struct ClaudeReviewer: SourceReviewer {
    let client: AnthropicClient

    public init(client: AnthropicClient) {
        self.client = client
    }

    public func review(_ program: Program) async throws -> Review {
        let data = try await client.answer(
            system: Prompts.review, prompt: try Prompts.review(program), schema: try .parse(Schemas.review)
        )
        return try JSONResource.decode(ReviewDraft.self, from: data).review
    }
}

/// Claude-app handoff: copy a prompt, paste the JSON reply back. Same schema and checks as the API path.
public enum Handoff {
    public static func researchPrompt(_ request: ResearchRequest) throws -> String {
        try wrap(Prompts.research, Prompts.research(request), Schemas.program)
    }

    public static func program(fromPasted text: String, id: UUID) throws -> Program {
        try JSONResource.decode(ProgramDraft.self, from: Data(extractJSON(text).utf8)).program(id: id)
    }

    public static func reviewPrompt(_ program: Program) throws -> String {
        try wrap(Prompts.review, Prompts.review(program), Schemas.review)
    }

    public static func review(fromPasted text: String) throws -> Review {
        try JSONResource.decode(ReviewDraft.self, from: Data(extractJSON(text).utf8)).review
    }

    static func wrap(_ system: String, _ prompt: String, _ schema: String) -> String {
        "\(system)\n\n\(prompt)\n\nReply with only a JSON object matching this schema:\n\(schema)"
    }

    /// Outermost `{…}`, so code fences or chatter around the reply are ignored.
    static func extractJSON(_ text: String) -> String {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return text }
        return String(text[start...end])
    }
}
