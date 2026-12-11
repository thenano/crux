import Testing

@testable import Domain

struct AIUsageTests {
    @Test func estimatesListPriceCost() throws {
        // 1M in × $4 + 0.1M out × $20 + 0.2M write × $5 + 1M read × $0.20 + 10 searches × $0.01 = $7.30
        let usage = AIUsage(
            model: "claude-opus-5-5", inputTokens: 1_000_000, outputTokens: 100_000, cacheWriteTokens: 200_000,
            cacheReadTokens: 1_000_000, webSearches: 10
        )
        #expect(abs(try #require(usage.estimatedCost) - 7.3) < 0.0001)
    }

    @Test func unknownModelHasNoCost() {
        #expect(AIUsage(model: "other").estimatedCost == nil)
    }
}
