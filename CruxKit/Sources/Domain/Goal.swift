import Foundation

/// How a goal competes for time and load. Lower raw value wins: rehab first, accessory last.
public enum GoalRole: Int, CaseIterable, Codable, Comparable, Sendable {
    /// Rehab and maintenance: pain and health goals, kept from AI unless shared.
    public var isHealth: Bool { [.rehab, .maintenance].contains(self) }

    /// Pain-guided; claims time and load first and its exercise wins over the same movement elsewhere.
    case rehab
    /// Sets the blocks and deloads.
    case primary
    case secondary
    /// Open-ended minimum dose (chronic back, knee): repeats its last phase for the whole plan.
    case maintenance
    /// Finishers: only joins existing sessions.
    case accessory

    public static func < (a: GoalRole, b: GoalRole) -> Bool { a.rawValue < b.rawValue }
}

/// A user's goal in their own words, with the researched Program that serves it.
public struct Goal: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var text: String
    public var role: GoalRole
    public var programID: Program.ID?
    public var targetDate: Date?

    public init(id: UUID, text: String, role: GoalRole, programID: Program.ID? = nil, targetDate: Date? = nil) {
        self.id = id
        self.text = text
        self.role = role
        self.programID = programID
        self.targetDate = targetDate
    }
}
