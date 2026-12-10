import Foundation

public enum GoalKind: Hashable, Codable, Sendable {
    case grade(Grade)
    case rehab(Region)
    case strength(Region)
    case mobility, core, back
}

public enum Priority: String, Codable, Sendable {
    case primary, side
}

public struct Goal: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var kind: GoalKind
    public var priority: Priority
    public var targetDate: Date?

    public init(id: UUID, kind: GoalKind, priority: Priority, targetDate: Date? = nil) {
        self.id = id
        self.kind = kind
        self.priority = priority
        self.targetDate = targetDate
    }
}
