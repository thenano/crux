/// Open equipment vocabulary. Ids come from research output, normalized ("Resistance band" → "resistance-band").
/// Users are asked about an item when a Program needs it.
public struct Equipment: Hashable, Comparable, Codable, Sendable, ExpressibleByStringLiteral {
    public let id: String

    public init(_ name: String) {
        id = name.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: "-")
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(id)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.id < rhs.id }
}
