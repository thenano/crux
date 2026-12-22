import Domain
import Foundation
import Testing

@testable import Platform

struct ClaudeAdvisorTests {
    let context = PlanContext(
        slots: [.init(id: "hang", name: "Max hangs", alternatives: [])], minuteChoices: [60], minutes: 60,
        days: [.saturday], order: [.strength, .climbing], place: "Crag", equipment: [], week: [])

    @Test func asksTheSmallModelWithNoToolsAndGatesTheReply() async throws {
        let reply = #"{"edits":[{"op":"remove","slot":"hang","on":[6]},{"op":"remove","slot":"x"}]}"#
        let http = FakeHTTP([(200, AIFixture.response(reply))])
        let recorded = Recorded()
        let advisor = try #require(
            try ClaudeAdvisor.make(keys: MemoryKeys(key: "k"), http: http, onUsage: recorded.add))
        #expect(advisor.isAvailable)
        let advice = try await advisor.advise("crag warm-ups too long", context: context)
        #expect(advice.edits == [.removeOn(slot: "hang", [.saturday])])
        #expect(advice.rejected == 1 && recorded.all.count == 1)
        let body = try JSONValue.parse(String(decoding: try #require(http.requests[0].httpBody), as: UTF8.self))
        #expect(body["model"]?.string == "claude-haiku-5-5" && body["tools"] == nil)
        let system = body["system"]?.array
        #expect(system?.count == 2 && system?[1]["cache_control"]?["type"]?.string == "ephemeral")
        #expect(system?[1]["text"]?.string?.contains("crag warm-ups") == false)
        #expect(body["messages"]?.array?[0]["content"]?.string?.contains("crag warm-ups too long") == true)
        #expect(http.requests[0].value(forHTTPHeaderField: "x-api-key") == "k")
    }

    @Test func noKeyNoAdvisorAndRefusalsThrow() async throws {
        #expect(try ClaudeAdvisor.make(keys: MemoryKeys(key: nil), http: FakeHTTP()) == nil)
        #expect(try ClaudeAdvisor.make(keys: MemoryKeys(key: ""), http: FakeHTTP()) == nil)
        let refused = FakeHTTP([(200, AIFixture.response("", stop: "refusal"))])
        let advisor = try #require(try ClaudeAdvisor.make(keys: MemoryKeys(key: "k"), http: refused))
        await #expect(throws: AIError.refused) { try await advisor.advise("x", context: context) }
        let cut = FakeHTTP([(200, AIFixture.response("{\"edits\": [", stop: "max_tokens"))])
        await #expect(throws: AIError.truncated) {
            try await AnthropicClient(http: cut, credential: .apiKey("k")).reply(system: "s", stable: "b", prompt: "p")
        }
        let empty = FakeHTTP([(200, #"{"content":[],"stop_reason":"end_turn"}"#)])
        await #expect(throws: AIError.noAnswer) {
            try await AnthropicClient(http: empty, credential: .apiKey("k")).reply(
                system: "s", stable: "b", prompt: "p")
        }
    }
}
