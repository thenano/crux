import Domain
import Foundation
import Observation

/// Onboarding (design 1): one question per page, chips first, typing optional. Goal chips are broad goals mapped to
/// bundled seeds; typing suggests specific seeds, and a typed goal nothing matches is kept for research. Every plan
/// gets the base strength seeds as add-ons. Stores only what PLAN.md allows: no name, email or birthdate.
@MainActor @Observable
public final class Onboarding {
    public enum Page: Int, CaseIterable, Sendable {
        case goal, conditions, you, days, minutes, peak, places, equipment
    }

    public static let placeChoices = ["Gym", "Home board", "Travel kit", "Crag"]
    public static let minuteChoices = [45, 60, 90, 120, 150, 180]

    public var page = Page.goal
    public private(set) var broad: BroadGoal?
    /// A specific seed, picked from the typed goal's suggestions.
    public private(set) var goalID: Program.ID?
    /// A goal in the user's words; typing clears a picked chip.
    public var goalText = "" {
        didSet {
            if !goalText.isEmpty {
                goalID = nil
                broad = nil
            }
        }
    }
    public private(set) var conditions: [Program.ID] = []
    public var experience = Experience.intermediate
    public var ageBand = AgeBand.adult
    public private(set) var days: Set<Weekday> = []
    public var minutes = 60
    public var climbFirst = false
    /// The date to peak by, if any; it sets the plan's length.
    public private(set) var peak: Date?
    /// In the order picked; the first is where sessions are built for.
    public private(set) var places: [String] = []
    /// What each place has; a newly picked place starts from its type's defaults.
    public private(set) var equipment: [String: Set<Equipment>] = [:]
    public private(set) var pending: Task<Void, Never>?

    let programs: [Program]
    let usage: any UsageCounter
    let makeID: () -> UUID
    /// The saved setup when editing the plan: its ids, equipment answers and start are kept where nothing changed.
    let saved: Setup?
    let restart: Bool

    public init(programs: [Program], usage: any UsageCounter, makeID: @escaping () -> UUID = UUID.init) {
        self.programs = programs
        self.usage = usage
        self.makeID = makeID
        saved = nil
        restart = false
    }

    /// The same pages, filled in from the saved setup (Edit plan). A goal whose Program isn't a goal chip (missing,
    /// or one that reads as a condition) shows as its text, so saving keeps it. An ended plan restarts on save.
    public init(
        editing setup: Setup, programs: [Program], usage: any UsageCounter, planEnded: Bool = false,
        makeID: @escaping () -> UUID = UUID.init
    ) {
        self.programs = programs
        self.usage = usage
        self.makeID = makeID
        saved = setup
        restart = planEnded
        broad = BroadGoal.matching(setup.goals)
        if broad == nil {
            let chips = Set(programs.filter { !$0.treatsCondition }.map(\.id))
            let main = setup.goals.filter { $0.role == .primary }
            goalID = main.compactMap(\.programID).first { chips.contains($0) }
            goalText = main.filter { $0.programID.map { !chips.contains($0) } ?? true }.map(\.text).joined()
        }
        conditions = setup.goals.filter { $0.role == .rehab }.compactMap(\.programID)
        experience = setup.profile.experience
        ageBand = setup.profile.ageBand
        days = setup.profile.days
        minutes = setup.profile.minutesPerSession
        climbFirst = setup.order.first == .climbing
        peak = setup.peak
        places = setup.profile.locations.map(\.name)
        equipment = setup.profile.locations.reduce(into: [:]) { $0[$1.name] = $1.equipment }
    }

    public var isEditing: Bool { saved != nil }

    /// The usual places plus any the saved setup has that aren't among them.
    public var placeOptions: [String] {
        Self.placeChoices + places.filter { !Self.placeChoices.contains($0) }
    }

    public var broadChoices: [BroadGoal] { BroadGoal.allCases.filter { $0.isAvailable(in: programs) } }
    /// Injuries only: base strength seeds carry prehab exercises but treat nothing.
    public var conditionChoices: [Program] {
        programs.filter { $0.treatsCondition && !BroadGoal.base.contains($0.goal) }
    }

    /// Seeds that fit the typed goal, best first.
    public var suggestions: [Program] { ProgramMatch(programs).matches(goalText) }

    public var canAdvance: Bool {
        switch page {
        case .goal: broad != nil || goalID != nil || !goalText.trimmingCharacters(in: .whitespaces).isEmpty
        case .conditions, .you, .minutes, .peak, .equipment: true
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

    public func pick(_ broad: BroadGoal) {
        goalText = ""
        goalID = nil
        self.broad = broad
        record(.onboardingGoal)
    }

    public func pick(goal id: Program.ID) {
        goalText = ""
        broad = nil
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
    public func choose(climbFirst: Bool) { self.climbFirst = climbFirst }

    /// A peak date starts 12 weeks out.
    public func choose(peaking: Bool) {
        peak = peaking ? peak ?? Date.now.addingTimeInterval(12 * 7 * 86_400) : nil
    }

    public func choose(peak: Date) { self.peak = peak }

    /// "45 min", "1 h", "1 h 30".
    public static func label(minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60)")
    }

    public func toggle(_ day: Weekday) {
        if days.remove(day) == nil { days.insert(day) }
    }

    public func toggle(place: String) {
        if let k = places.firstIndex(of: place) {
            places.remove(at: k)
        } else {
            places.append(place)
            if equipment[place] == nil { equipment[place] = Equipment.defaults(for: place) }
        }
    }

    public func toggle(_ item: Equipment, at place: String) {
        equipment[place] = equipment(at: place).symmetricDifference([item])
        record(.onboardingEquipment)
    }

    public func equipment(at place: String) -> Set<Equipment> { equipment[place] ?? [] }

    /// For a place's checklist row.
    public func toggler(at place: String) -> (Equipment) -> Void {
        { [weak self] in self?.toggle($0, at: place) }
    }

    public func finish(now: Date, calendar: Calendar = .current) -> Setup {
        let picked = [goalID].compactMap { id in programs.first { $0.id == id } }
        let typed = goalText.trimmingCharacters(in: .whitespaces)
        let main =
            broad?.goals(in: programs, makeID: makeID)
            ?? picked.map(goal) + (typed.isEmpty ? [] : [Goal(id: makeID(), text: typed, role: .primary)])
        let side = conditions.compactMap { id in programs.first { $0.id == id } }.map(goal)
        let base = BroadGoal.baseGoals(in: programs, makeID: makeID)
        let kept = saved?.profile.locations ?? []
        let locations = places.map { name in
            var place = kept.first { $0.name == name } ?? Location(id: makeID(), name: name, equipment: [])
            place.equipment = equipment(at: name)
            return place
        }
        var seen = Set<Goal.ID>()
        let goals = (main + side + base).map(reuse).filter { seen.insert($0.id).inserted }
        var profile =
            saved?.profile
            ?? Profile(
                ageBand: ageBand, experience: experience, grades: [], days: days, minutesPerSession: minutes,
                locations: locations)
        profile.ageBand = ageBand
        profile.experience = experience
        profile.days = days
        profile.minutesPerSession = minutes
        profile.locations = locations
        let place = saved?.locationID.flatMap { id in locations.first { $0.id == id } } ?? locations.first
        record(isEditing ? .planEdited : .onboardingFinished)
        // Swaps and removals belong to the plan they were made in: a new plan starts without them.
        let samePlan = saved.flatMap { !restart && $0.goals == goals ? $0 : nil }
        var setup = Setup(
            profile: profile, goals: goals, locationID: place?.id,
            start: samePlan?.start ?? Plan.monday(of: now, calendar: calendar), swaps: samePlan?.swaps ?? [:],
            removed: samePlan?.removed ?? [],
            order: climbFirst ? [.climbing, .strength] : [.strength, .climbing], peak: peak)
        if let saved {
            // Places kept, unless the place itself is gone.
            let ids = Set(locations.map(\.id))
            setup.places = saved.places.filter { ids.contains($0.value) }
            setup.sessionPlaces = (samePlan?.sessionPlaces ?? [:]).filter { ids.contains($0.value) }
        } else {
            setup.weekendsAtTheCrag(makeID: makeID)
        }
        return setup
    }

    func goal(_ program: Program) -> Goal {
        Goal(
            id: makeID(), text: program.goal, role: program.treatsCondition ? .rehab : .primary, programID: program.id)
    }

    /// A goal the saved setup already has keeps its id and Program, taking its new role; a typed goal matches by text.
    func reuse(_ goal: Goal) -> Goal {
        guard
            var old = saved?.goals.first(where: { old in
                goal.programID.map { old.programID == $0 } ?? (old.text == goal.text)
            })
        else { return goal }
        old.role = goal.role
        return old
    }

    func record(_ event: UsageEvent) {
        let previous = pending
        pending = Task { [usage] in
            await previous?.value
            await usage.record(event)
        }
    }
}
