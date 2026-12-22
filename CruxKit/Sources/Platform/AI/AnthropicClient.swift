import Domain
import Foundation

/// API key (BYO, from Keychain) or short-lived OAuth token (dev: `ant auth print-credentials --access-token`).
public enum Credential: Sendable {
    case apiKey(String)
    case bearer(String)
}

/// Minimal Messages API client (no Swift SDK exists). One structured-output request with web research tools;
/// resumes `pause_turn` up to `maxPauses`.
public struct AnthropicClient: Sendable {
    public static let defaultModel = "claude-opus-5-5"

    let http: any HTTPClient
    let credential: Credential
    public var model: String
    public var maxPauses: Int
    /// Cap per request on each web tool; searches are billed and every result is re-read by the model.
    public var maxWebUses: Int
    /// Called with every response's usage, including paused ones.
    let onUsage: @Sendable (AIUsage) -> Void

    public init(
        http: any HTTPClient, credential: Credential, model: String = Self.defaultModel, maxPauses: Int = 5,
        maxWebUses: Int = 10, onUsage: @escaping @Sendable (AIUsage) -> Void = { _ in }
    ) {
        self.http = http
        self.credential = credential
        self.model = model
        self.maxPauses = maxPauses
        self.maxWebUses = maxWebUses
        self.onUsage = onUsage
    }

    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    var tools: JSONValue {
        .array(
            [("web_search_20260318", "web_search"), ("web_fetch_20260318", "web_fetch")].map {
                .object(["type": .string($0.0), "name": .string($0.1), "max_uses": .number(Double(maxWebUses))])
            })
    }

    /// Server-side refusal fallback exists only on these model lines (not Haiku).
    var hasFallback: Bool {
        ["claude-opus-5", "claude-sonnet-5-5", "claude-fable-5"].contains { model.hasPrefix($0) }
    }

    /// Returns the final answer's text: JSON matching `schema`, or, with no schema, whatever the prompt asked for.
    /// Large schemas go in the prompt: the API won't compile them alongside the web tools.
    public func answer(system: String, prompt: String, schema: JSONValue?) async throws -> Data {
        var messages: [JSONValue] = [.object(["role": .string("user"), "content": .string(prompt)])]
        var container: JSONValue?
        for _ in 0...maxPauses {
            var body: [String: JSONValue] = [
                "model": .string(model),
                "max_tokens": .number(32000),  // thinking counts toward it; long programs exceeded 16k
                "system": .string(system),
                "messages": .array(messages),
                "tools": tools,
                "cache_control": .object(["type": .string("ephemeral")]),
                "output_config": .object(
                    [
                        "effort": .string("high"),
                        "format": schema.map { .object(["type": .string("json_schema"), "schema": $0]) },
                    ]
                    .compactMapValues(\.self)),
            ]
            body["container"] = container
            if hasFallback { body["fallbacks"] = .string("default") }
            let response = try await send(.object(body))
            onUsage(Self.usage(response, fallbackModel: model))
            if let id = response["container"]?["id"] { container = id }
            try Self.check(response)
            switch response["stop_reason"]?.string {
            case "pause_turn":
                messages.append(.object(["role": .string("assistant"), "content": response["content"] ?? .array([])]))
            default: return try Self.finalText(response)
            }
        }
        throw AIError.tooManyPauses
    }

    /// One short answer with no tools: the reply's text. `stable` stays the same between calls, so it's cached.
    public func reply(system: String, stable: String, prompt: String, maxTokens: Int = 2_000) async throws -> String {
        let response = try await send(
            .object([
                "model": .string(model), "max_tokens": .number(Double(maxTokens)),
                "system": .array([
                    .object(["type": .string("text"), "text": .string(system)]),
                    .object([
                        "type": .string("text"), "text": .string(stable),
                        "cache_control": .object(["type": .string("ephemeral")]),
                    ]),
                ]),
                "messages": .array([.object(["role": .string("user"), "content": .string(prompt)])]),
            ]))
        onUsage(Self.usage(response, fallbackModel: model))
        try Self.check(response)
        return String(decoding: try Self.finalText(response), as: UTF8.self)
    }

    /// A refused or cut-off reply has no usable answer.
    static func check(_ response: JSONValue) throws {
        switch response["stop_reason"]?.string {
        case "refusal": throw AIError.refused
        case "max_tokens": throw AIError.truncated
        default: break
        }
    }

    func send(_ body: JSONValue) async throws -> JSONValue {
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 600)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        switch credential {
        case .apiKey(let key): request.setValue(key, forHTTPHeaderField: "x-api-key")
        case .bearer(let token): request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        }
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if hasFallback { request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") }
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await http.data(for: request)
        switch response.statusCode {
        case 200: return try JSONDecoder().decode(JSONValue.self, from: data)
        case 401, 403: throw AIError.badKey
        default:
            let message = (try? JSONDecoder().decode(JSONValue.self, from: data))?["error"]?["message"]?.string ?? ""
            throw AIError.http(response.statusCode, message)
        }
    }

    /// Usage of one response, attributed to the model that served it.
    static func usage(_ response: JSONValue, fallbackModel: String) -> AIUsage {
        let u = response["usage"]
        func int(_ value: JSONValue?) -> Int {
            if case .number(let n) = value { Int(n) } else { 0 }
        }
        return AIUsage(
            model: response["model"]?.string ?? fallbackModel, inputTokens: int(u?["input_tokens"]),
            outputTokens: int(u?["output_tokens"]), cacheWriteTokens: int(u?["cache_creation_input_tokens"]),
            cacheReadTokens: int(u?["cache_read_input_tokens"]),
            webSearches: int(u?["server_tool_use"]?["web_search_requests"])
        )
    }

    /// Text blocks after the last non-text block (tool results), joined.
    static func finalText(_ response: JSONValue) throws -> Data {
        let blocks = response["content"]?.array ?? []
        let tail = blocks.reversed().prefix { $0["type"]?.string == "text" }.reversed()
        let text = tail.compactMap { $0["text"]?.string }.joined()
        guard !text.isEmpty else { throw AIError.noAnswer }
        return Data(text.utf8)
    }
}
