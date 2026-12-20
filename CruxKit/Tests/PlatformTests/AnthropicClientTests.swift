import Domain
import Foundation
import Testing

@testable import Platform

struct JSONValueTests {
    @Test func roundTripsEveryKind() throws {
        let value = try JSONValue.parse(#"{"a":[null,true,1.5,"s",{"b":[]}]}"#)
        #expect(try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value)) == value)
        #expect(value["a"]?.array?.count == 5 && value["a"]?.array?[3].string == "s")
        #expect(value["missing"] == nil && JSONValue.null["a"] == nil && JSONValue.null.string == nil)
        #expect(JSONValue.null.array == nil)
    }
}

struct AnthropicClientTests {
    let schema = JSONValue.object(["type": .string("object")])

    func client(_ http: FakeHTTP, maxPauses: Int = 5) -> AnthropicClient {
        AnthropicClient(http: http, credential: .apiKey("test-key"), maxPauses: maxPauses)
    }

    @Test func bearerTokenUsesAuthorizationHeader() async throws {
        let http = FakeHTTP([(200, AIFixture.response("{}"))])
        _ = try await AnthropicClient(http: http, credential: .bearer("tok")).answer(
            system: "s", prompt: "p", schema: schema)
        #expect(http.requests[0].value(forHTTPHeaderField: "authorization") == "Bearer tok")
        #expect(http.requests[0].value(forHTTPHeaderField: "x-api-key") == nil)
    }

    @Test func reportsUsageOfEveryResponse() async throws {
        let usage =
            #","model":"claude-opus-5-5","usage":{"input_tokens":1000,"output_tokens":200,"cache_creation_input_tokens":0,"cache_read_input_tokens":500,"server_tool_use":{"web_search_requests":3}}}"#
        let paused = String(AIFixture.response("", stop: "pause_turn").dropLast()) + usage
        let done = String(AIFixture.response("{}").dropLast()) + #","usage":{"input_tokens":10}}"#
        let http = FakeHTTP([(200, paused), (200, done)])
        let recorded = Recorded()
        _ = try await AnthropicClient(http: http, credential: .apiKey("k"), onUsage: recorded.add)
            .answer(system: "s", prompt: "p", schema: schema)
        #expect(
            recorded.all == [
                AIUsage(
                    model: "claude-opus-5-5", inputTokens: 1000, outputTokens: 200, cacheReadTokens: 500, webSearches: 3
                ),
                AIUsage(model: "claude-opus-5-5", inputTokens: 10),
            ])
    }

    func body(_ request: URLRequest) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: request.httpBody!)
    }

    @Test func sendsStructuredResearchRequest() async throws {
        let http = FakeHTTP([(200, AIFixture.response(#"{"ok":true}"#))])
        let data = try await client(http).answer(system: "sys", prompt: "hi", schema: schema)
        #expect(String(decoding: data, as: UTF8.self) == #"{"ok":true}"#)
        let request = http.requests[0]
        #expect(request.url == AnthropicClient.endpoint && request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "test-key")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
        let b = try body(request)
        #expect(b["model"]?.string == "claude-opus-5-5" && b["system"]?.string == "sys")
        #expect(b["fallbacks"]?.string == "default" && b["container"] == nil)
        #expect(b["output_config"]?["format"]?["schema"] == schema)
        #expect(b["tools"]?.array?.compactMap { $0["type"]?.string } == ["web_search_20260318", "web_fetch_20260318"])
        #expect(b["tools"]?.array?.allSatisfy { $0["max_uses"] == .number(10) } == true)
        #expect(b["cache_control"]?["type"]?.string == "ephemeral")
        #expect(b["max_tokens"] == .number(32000))
    }

    @Test func withoutSchemaSendsNoFormat() async throws {
        let http = FakeHTTP([(200, AIFixture.response("{}"))])
        _ = try await client(http).answer(system: "s", prompt: "p", schema: nil)
        let config = try body(http.requests[0])["output_config"]
        #expect(config?["format"] == nil && config?["effort"]?.string == "high")
    }

    @Test func haikuSendsNoFallback() async throws {
        let http = FakeHTTP([(200, AIFixture.response("{}"))])
        _ = try await AnthropicClient(http: http, credential: .apiKey("k"), model: "claude-haiku-5-5", maxWebUses: 3)
            .answer(system: "s", prompt: "p", schema: schema)
        let b = try body(http.requests[0])
        #expect(b["fallbacks"] == nil && http.requests[0].value(forHTTPHeaderField: "anthropic-beta") == nil)
        #expect(b["tools"]?.array?.first?["max_uses"] == .number(3))
    }

    @Test func resumesPausedTurnsWithContainer() async throws {
        let http = FakeHTTP([
            (200, AIFixture.response("", stop: "pause_turn", container: "c1")), (200, AIFixture.response("{}")),
        ])
        _ = try await client(http).answer(system: "s", prompt: "p", schema: schema)
        let second = try body(http.requests[1])
        #expect(second["messages"]?.array?.count == 2)
        #expect(second["messages"]?.array?[1]["role"]?.string == "assistant")
        #expect(second["container"]?.string == "c1")
    }

    @Test func stopsAfterTooManyPauses() async {
        let pause = AIFixture.response("", stop: "pause_turn")
        let http = FakeHTTP(Array(repeating: (200, pause), count: 4))
        await #expect(throws: AIError.tooManyPauses) {
            try await client(http, maxPauses: 3).answer(system: "s", prompt: "p", schema: schema)
        }
    }

    @Test(arguments: [
        ("refusal", AIError.refused), ("max_tokens", AIError.truncated),
    ])
    func stopReasonsThrow(stop: String, error: AIError) async {
        let http = FakeHTTP([(200, AIFixture.response("x", stop: stop))])
        await #expect(throws: error) { try await client(http).answer(system: "s", prompt: "p", schema: schema) }
    }

    @Test(arguments: [(401, AIError.badKey), (403, AIError.badKey), (529, AIError.http(529, ""))])
    func httpErrors(status: Int, error: AIError) async {
        let http = FakeHTTP([(status, "{}")])
        await #expect(throws: error) { try await client(http).answer(system: "s", prompt: "p", schema: schema) }
    }

    @Test func httpErrorCarriesAPIMessage() async {
        let http = FakeHTTP([(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"bad field"}}"#)]
        )
        await #expect(throws: AIError.http(400, "bad field")) {
            try await client(http).answer(system: "s", prompt: "p", schema: schema)
        }
    }

    @Test func emptyAnswerThrows() async {
        let http = FakeHTTP([(200, #"{"stop_reason":"end_turn","content":[{"type":"web_search_tool_result"}]}"#)])
        await #expect(throws: AIError.noAnswer) {
            try await client(http).answer(system: "s", prompt: "p", schema: schema)
        }
        let none = FakeHTTP([(200, #"{"stop_reason":"end_turn"}"#)])
        await #expect(throws: AIError.noAnswer) {
            try await client(none).answer(system: "s", prompt: "p", schema: schema)
        }
    }

    @Test func pauseWithoutContentStillResumes() async throws {
        let http = FakeHTTP([(200, #"{"stop_reason":"pause_turn"}"#), (200, AIFixture.response("{}"))])
        _ = try await client(http).answer(system: "s", prompt: "p", schema: schema)
        #expect(try body(http.requests[1])["messages"]?.array?[1]["content"] == .array([]))
    }
}
