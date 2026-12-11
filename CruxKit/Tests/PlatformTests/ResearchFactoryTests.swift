import Domain
import Foundation
import Testing

@testable import Platform

struct MemoryKeys: KeyStore {
    let key: String?
    func save(_ key: String) throws {}
    func load() throws -> String? { key }
    func delete() throws {}
}

struct ResearchFactoryTests {
    @Test func defaultUsageHandlerIgnoresUsage() async throws {
        let http = FakeHTTP([(200, AIFixture.response(AIFixture.programJSON))])
        let pipeline = try #require(try ResearchFactory.pipeline(keys: MemoryKeys(key: "k"), http: http))
        _ = try? await pipeline.run(ResearchRequest(goal: "g", experience: .new, ageBand: .adult))
        #expect(http.requests.count >= 1)
    }

    @Test func usesModelPerPass() async throws {
        let http = FakeHTTP([
            (200, AIFixture.response(AIFixture.programJSON)), (404, ""),
            (200, AIFixture.response(AIFixture.reviewJSON)),
        ])
        let pipeline = ResearchFactory.pipeline(
            credential: .apiKey("k"), http: http,
            models: ResearchModels(research: "claude-sonnet-5-5", review: "claude-haiku-5-5"),
            onUsage: { _ in })
        _ = try? await pipeline.run(ResearchRequest(goal: "g", experience: .new, ageBand: .adult))
        let models = try http.requests.filter { $0.url?.host() == "api.anthropic.com" }
            .map { try JSONDecoder().decode(JSONValue.self, from: $0.httpBody!)["model"]?.string }
        #expect(models == ["claude-sonnet-5-5", "claude-haiku-5-5"])
    }

    @Test func noKeyMeansNoPipeline() throws {
        #expect(try ResearchFactory.pipeline(keys: MemoryKeys(key: nil), http: FakeHTTP()) == nil)
        #expect(try ResearchFactory.pipeline(keys: MemoryKeys(key: ""), http: FakeHTTP()) == nil)
    }

    @Test func runsResearchVerifyAndReviewEndToEnd() async throws {
        let work =
            #"{"message":{"title":["Eccentric exercise for lateral elbow tendinopathy"],"author":[{"family":"Cullinane"}],"issued":{"date-parts":[[2014]]}}}"#
        let http = FakeHTTP([
            (200, AIFixture.response(AIFixture.programJSON)), (200, work),
            (200, AIFixture.response(AIFixture.reviewJSON.replacingOccurrences(of: #","bogus""#, with: ""))),
        ])
        let recorded = Recorded()
        let pipeline = try #require(
            try ResearchFactory.pipeline(keys: MemoryKeys(key: "k"), http: http, onUsage: recorded.add))
        let program = try await pipeline.run(ResearchRequest(goal: "Tennis elbow", experience: .new, ageBand: .adult))
        #expect(program.exercises.map(\.id) == ["wrist-ext"])
        #expect(program.grade(of: "wrist-ext") == .moderate)
        #expect(http.requests.map { $0.url?.host() } == ["api.anthropic.com", "api.crossref.org", "api.anthropic.com"])
        #expect(recorded.all.count == 2)
    }
}
