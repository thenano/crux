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

    /// The program schema is too large to enforce alongside web tools, so it goes in the prompt and the reply is
    /// read like a pasted one.
    public func research(_ request: ResearchRequest, progress: @escaping @Sendable (ResearchStep) -> Void)
        async throws -> Program
    {
        progress(.reading)
        let data = try await client.answer(
            system: Prompts.research, prompt: Handoff.jsonOnly(try Prompts.research(request), Schemas.program),
            schema: nil)
        return try Handoff.draft(fromPasted: String(decoding: data, as: UTF8.self), id: makeID())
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
public enum HandoffError: Error, Equatable {
    case tooLong
}

public enum Handoff {
    public static func researchPrompt(_ request: ResearchRequest) throws -> String {
        try wrap(Prompts.research, Prompts.research(request), Schemas.program)
    }

    /// A pasted Program with its sources verified. Only `finish` turns it into a Program, so the paste path can't
    /// skip verification, review or the gate.
    public struct Pending: PastedResearch {
        let program: Program

        public func reviewPrompt() throws -> String {
            try Handoff.reviewPrompt(self)
        }

        public func finish(review: String, for request: ResearchRequest) throws -> Program {
            try Handoff.finish(self, reviewPasted: review, for: request)
        }
    }

    public static let maxPastedCharacters = 200_000

    public static func program(fromPasted text: String, id: UUID, verifier: any SourceVerifier) async throws -> Pending
    {
        var program = try draft(fromPasted: text, id: id)
        try ResearchGate.validate(program)
        program.sources = await ResearchPipeline.verified(program.sources, by: verifier)
        return Pending(program: program)
    }

    public static func reviewPrompt(_ pending: Pending) throws -> String {
        try wrap(Prompts.review, Prompts.review(pending.program), Schemas.review)
    }

    /// Applies the pasted review through the gate; the result still needs the user's approval.
    public static func finish(_ pending: Pending, reviewPasted text: String, for request: ResearchRequest) throws
        -> Program
    {
        try ResearchGate.apply(review(fromPasted: text), to: pending.program, for: request)
    }

    static func draft(fromPasted text: String, id: UUID) throws -> Program {
        try JSONResource.decode(ProgramDraft.self, from: Data(extractJSON(text).utf8)).program(id: id)
    }

    static func review(fromPasted text: String) throws -> Review {
        try JSONResource.decode(ReviewDraft.self, from: Data(extractJSON(text).utf8)).review
    }

    static func wrap(_ system: String, _ prompt: String, _ schema: String) -> String {
        "\(system)\n\n\(jsonOnly(prompt, schema))"
    }

    static func jsonOnly(_ prompt: String, _ schema: String) -> String {
        "\(prompt)\n\nReply with only a JSON object matching this schema:\n\(schema)"
    }

    /// Outermost `{…}`, so code fences or chatter around the reply are ignored.
    static func extractJSON(_ text: String) throws(HandoffError) -> String {
        guard text.count <= maxPastedCharacters else { throw .tooLong }
        return String(text.outermostJSONObject ?? Substring(text))
    }
}

/// The handoff as the app uses it: verified with `verifier`, new Programs get fresh ids.
public struct ClaudeAppHandoff: ResearchHandoff {
    let verifier: any SourceVerifier
    let makeID: @Sendable () -> UUID

    public init(verifier: any SourceVerifier, makeID: @escaping @Sendable () -> UUID = UUID.init) {
        self.verifier = verifier
        self.makeID = makeID
    }

    public func prompt(for request: ResearchRequest) throws -> String {
        try Handoff.researchPrompt(request)
    }

    public func paste(_ reply: String) async throws -> any PastedResearch {
        try await Handoff.program(fromPasted: reply, id: makeID(), verifier: verifier)
    }
}
