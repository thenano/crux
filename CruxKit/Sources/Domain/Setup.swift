import Foundation

/// What onboarding collects and Settings changes: the profile, goals, and the location sessions are built for.
public struct Setup: Hashable, Codable, Sendable {
    public var profile: Profile
    public var goals: [Goal]
    /// Sticky: every session uses it until the user picks another.
    public var locationID: Location.ID?
    public var start: Date

    public init(profile: Profile, goals: [Goal], locationID: Location.ID?, start: Date) {
        self.profile = profile
        self.goals = goals
        self.locationID = locationID
        self.start = start
    }

    public var location: Location? {
        profile.locations.first { $0.id == locationID } ?? profile.locations.first
    }

    public mutating func use(_ id: Location.ID) {
        locationID = id
    }

    /// Saves an on-demand equipment answer to the current location.
    public mutating func answer(_ item: Equipment, has: Bool) {
        guard let id = location?.id, let k = profile.locations.firstIndex(where: { $0.id == id }) else { return }
        profile.locations[k].answer(item, has: has)
    }
}

/// Where the Setup is kept (Repository pattern).
public protocol SetupRepository: Sendable {
    func setup() async throws -> Setup?
    func save(_ setup: Setup) async throws
    func deleteAll() async throws
}
