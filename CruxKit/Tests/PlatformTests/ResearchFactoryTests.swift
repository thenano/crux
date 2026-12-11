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
        let pipeline = try #require(try ResearchFactory.pipeline(keys: MemoryKeys(key: "k"), http: http))
        let program = try await pipeline.run(ResearchRequest(goal: "Tennis elbow", experience: .new, ageBand: .adult))
        #expect(program.exercises.map(\.id) == ["wrist-ext"])
        #expect(program.grade(of: "wrist-ext") == .moderate)
        #expect(http.requests.map { $0.url?.host() } == ["api.anthropic.com", "api.crossref.org", "api.anthropic.com"])
    }
}
