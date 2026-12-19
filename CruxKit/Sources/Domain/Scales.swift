/// Rate of perceived exertion, 1–10 in half steps.
public struct RPE: Hashable, Comparable, Codable, Sendable {
    public let value: Double

    /// Rounds to the nearest half and clamps to 1...10.
    public init(_ value: Double) {
        self.value = min(10, max(1, (value * 2).rounded() / 2))
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.value < rhs.value }
}

/// Pain 0–10.
public struct Pain: Hashable, Comparable, Codable, Sendable {
    public let value: Int

    public init(_ value: Int) {
        self.value = min(10, max(0, value))
    }

    /// Pain rule: ≤ 3/10 is OK to train through (if settled next morning).
    public static let okLine = 3
    public var isAcceptable: Bool { value <= Self.okLine }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.value < rhs.value }
}
