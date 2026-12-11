/// Tokens and server-tool calls for one model response. Recorded on-device to track AI spend.
public struct AIUsage: Hashable, Codable, Sendable {
    public var model: String
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheWriteTokens: Int
    public var cacheReadTokens: Int
    public var webSearches: Int

    public init(
        model: String, inputTokens: Int = 0, outputTokens: Int = 0, cacheWriteTokens: Int = 0, cacheReadTokens: Int = 0,
        webSearches: Int = 0
    ) {
        self.model = model
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.cacheReadTokens = cacheReadTokens
        self.webSearches = webSearches
    }

    /// List-price estimate in USD; nil for a model without a known price. Not the provider's bill.
    public var estimatedCost: Double? {
        guard let p = AIPrice.list[model] else { return nil }
        let tokens =
            Double(inputTokens) * p.input + Double(outputTokens) * p.output + Double(cacheWriteTokens) * p.input * 1.25
            + Double(cacheReadTokens) * p.cacheRead
        return tokens / 1_000_000 + Double(webSearches) * AIPrice.perWebSearch
    }
}

/// Public list prices per million tokens (USD). Update when prices change.
public struct AIPrice: Sendable {
    public let input, output, cacheRead: Double

    public static let perWebSearch = 0.01
    public static let list: [String: AIPrice] = [
        "claude-opus-5-5": AIPrice(input: 4, output: 20, cacheRead: 0.2),
        "claude-opus-4-8": AIPrice(input: 5, output: 25, cacheRead: 0.5),
        "claude-sonnet-5-5": AIPrice(input: 2, output: 10, cacheRead: 0.1),
        "claude-haiku-5-5": AIPrice(input: 0.1, output: 0.5, cacheRead: 0.01),
    ]
}
