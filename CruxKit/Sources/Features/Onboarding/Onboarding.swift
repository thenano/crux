import Domain
import Foundation
import Observation

/// Onboarding (design 1): one question per page, chips first, typing optional. Goals match bundled seed Programs;
/// a typed goal nothing matches is kept for research. Stores only what PLAN.md allows: no name, email or birthdate.
@MainActor @Observable
public final class Onboarding {
    public enum Page: Int, CaseIterable, Sendable {
        case goal, conditions, you, days, minutes, places
    }

    public static let placeChoices = ["Gym", "Home board", "Travel kit", "Crag"]
    public static let minuteChoices = [30, 45, 60, 90]

    public var page = Page.goal
    public private(set) var goalID: Program.ID?
    /// A goal in the user's words; typing clears a picked chip.
    public var goalText = "" {
        didSet { if !goalText.isEmpty { goalID = nil } }
    }
    public private(set) var conditions: [Program.ID] = []
    public var experience = Experience.intermediate
    public var ageBand = AgeBand.adult
    public private(set) var days: Set<Weekday> = []
    public var minutes = 60
    /// In the order picked; the first is where sessions are built for.
    public private(set) var places: [String] = []
    public private(set) var pending: Task<Void, Never>?

    let programs: [Program]
    let usage: any UsageCounter
    let makeID: () -> UUID

    public init(programs: [Program], usage: any UsageCounter, makeID: @escaping () -> UUID = UUID.init) {
        self.programs = programs
        self.usage = usage
        self.makeID = makeID
    }

    public var goalChoices: [Program] { programs.filter { !$0.treatsCondition } }
    public var conditionChoices: [Program] { programs.filter(\.treatsCondition) }

    /// Seeds that fit the typed goal, best first.
    public var suggestions: [Program] { ProgramMatch(programs).matches(goalText) }

    public var canAdvance: Bool {
        switch page {
        case .goal: goalID != nil || !goalText.trimmingCharacters(in: .whitespaces).isEmpty
        case .conditions, .you, .minutes: true
        case .days: !days.isEmpty
        case .places: !places.isEmpty
        }
    }

    public var isLast: Bool { page == Page.allCases.last }

    public func next() {
        guard canAdvance, let following = Page(rawValue: page.rawValue + 1) else { return }
        page = following
        record(.onboardingNext)
    }

    public func back() {
        page = Page(rawValue: page.rawValue - 1) ?? page
        record(.onboardingBack)
    }

    public func pick(goal id: Program.ID) {
        goalText = ""
        goalID = id
        record(.onboardingGoal)
    }

    public func toggle(condition id: Program.ID) {
        if let k = conditions.firstIndex(of: id) { conditions.remove(at: k) } else { conditions.append(id) }
        record(.onboardingCondition)
    }

    public func choose(_ experience: Experience) { self.experience = experience }
    public func choose(_ ageBand: AgeBand) { self.ageBand = ageBand }
    public func choose(minutes: Int) { self.minutes = minutes }

    public func toggle(_ day: Weekday) {
        if days.remove(day) == nil { days.insert(day) }
    }

    public func toggle(place: String) {
        if let k = places.firstIndex(of: place) { places.remove(at: k) } else { places.append(place) }
    }

    public func finish(now: Date, calendar: Calendar = .current) -> Setup {
        let picked = [goalID].compactMap { id in programs.first { $0.id == id } }
        let typed = goalText.trimmingCharacters(in: .whitespaces)
        let main = picked.map(goal) + (typed.isEmpty ? [] : [Goal(id: makeID(), text: typed, role: .primary)])
        let side = conditions.compactMap { id in programs.first { $0.id == id } }.map(goal)
        let locations = places.map { Location(id: makeID(), name: $0, equipment: []) }
        record(.onboardingFinished)
        return Setup(
            profile: Profile(
                ageBand: ageBand, experience: experience, grades: [], days: days, minutesPerSession: minutes,
                locations: locations),
            goals: main + side, locationID: locations.first?.id, start: Plan.monday(of: now, calendar: calendar))
    }

    func goal(_ program: Program) -> Goal {
        Goal(
            id: makeID(), text: program.goal, role: program.treatsCondition ? .rehab : .primary, programID: program.id)
    }

    func record(_ event: UsageEvent) {
        let previous = pending
        pending = Task { [usage] in
            await previous?.value
            await usage.record(event)
        }
    }
}
