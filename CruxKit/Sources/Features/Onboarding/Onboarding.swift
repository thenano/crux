import Domain
import Foundation
import Observation

/// Onboarding (design 1): one question per page, chips first, typing optional. Goal chips are broad goals mapped to
/// bundled seeds; typing suggests specific seeds, and a typed goal nothing matches is kept for research. Side goals
/// add work; pains go through triage and say whether they limit training. Every plan gets the base strength seeds as
/// add-ons. Stores only what PLAN.md allows: no name, email or birthdate.
@MainActor @Observable
public final class Onboarding: Identifiable {
    public enum Page: Int, CaseIterable, Sendable {
        case goal, side, conditions, you, days, minutes, peak, places, equipment
    }

    public static let minuteChoices = [45, 60, 90, 120, 150, 180]
    public static let lightMinuteChoices = [20, 30, 45, 60, 90]
    /// A new peak date starts this far out.
    static let defaultPeakWeeks = 12
    /// The earliest peak date offered.
    static let minPeakWeeks = 4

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
    public private(set) var sides: Set<SideGoal> = []
    /// Side goals in the user's words, kept for research.
    public private(set) var typedSides: [String] = []
    public var sideText = ""
    /// A pain somewhere not listed, in the user's words.
    public var painText = ""
    public private(set) var ailments: [Ailment] = []
    /// The pain being triaged: its area, the question on screen, and the goal it resolved to.
    public private(set) var area: BodyArea?
    public private(set) var question: Triage?
    public private(set) var resolved: String?
    public private(set) var flags: Set<RedFlag> = []
    public private(set) var side = Side.both
    public var experience = Experience.intermediate
    public var ageBand = AgeBand.adult
    public private(set) var days: Set<Weekday> = []
    public var minutes = 60
    /// Training days for core, mobility and care only, and their length.
    public private(set) var lightDays: Set<Weekday> = []
    public var lightMinutes = Profile.defaultLightMinutes
    /// Usual start per training day, minutes after midnight.
    public private(set) var starts: [Weekday: Int] = [:]
    public var climbFirst = false
    public var detrained = false
    /// Optional, kept on this phone; sizes added-weight steps.
    public var weightKg: Double?
    /// Period tracking: nil off; else whether on hormonal contraception.
    public var cycle: Bool?
    /// The last period's first day, when she remembers it.
    public private(set) var lastPeriod: Date?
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
    let now: () -> Date
    /// The saved setup when editing the plan: its ids, equipment answers and start are kept where nothing changed.
    let saved: Setup?
    let restart: Bool

    public init(
        programs: [Program], usage: any UsageCounter, makeID: @escaping () -> UUID = UUID.init,
        now: @escaping () -> Date = Date.init
    ) {
        self.programs = programs
        self.usage = usage
        self.makeID = makeID
        self.now = now
        saved = nil
        restart = false
    }

    /// The same pages, filled in from the saved setup (Edit plan). A goal whose Program isn't a goal chip (missing,
    /// or one that reads as a condition) shows as its text, so saving keeps it. An ended plan restarts on save.
    public init(
        editing setup: Setup, programs: [Program], usage: any UsageCounter, planEnded: Bool = false,
        makeID: @escaping () -> UUID = UUID.init, now: @escaping () -> Date = Date.init
    ) {
        self.programs = programs
        self.usage = usage
        self.makeID = makeID
        self.now = now
        saved = setup
        restart = planEnded
        broad = BroadGoal.matching(setup.goals)
        if broad == nil {
            let chips = Set(programs.filter { !$0.treatsCondition }.map(\.id))
            let main = setup.goals.filter { $0.role == .primary }
            goalID = main.compactMap(\.programID).first { chips.contains($0) }
            goalText = main.filter { $0.programID.map { !chips.contains($0) } ?? true }.map(\.text).joined()
        }
        let broadSeeds = Set(broad?.seeds ?? [])
        let secondary = setup.goals.filter { $0.role == .secondary && !broadSeeds.contains($0.text) }
        sides = Set(SideGoal.allCases.filter { side in secondary.contains { $0.text == side.seed } })
        typedSides = secondary.map(\.text).filter { text in !SideGoal.allCases.contains { $0.seed == text } }
        ailments = setup.ailments
        experience = setup.profile.experience
        detrained = setup.profile.detrained ?? false
        weightKg = setup.profile.weightKg
        cycle = setup.profile.cycle?.hormonal
        ageBand = setup.profile.ageBand
        days = setup.profile.days
        minutes = setup.profile.minutesPerSession
        lightDays = setup.profile.light
        lightMinutes = setup.profile.lightMinutes ?? Profile.defaultLightMinutes
        starts = setup.profile.starts ?? [:]
        climbFirst = setup.order.first == .climbing
        peak = setup.peak
        places = setup.profile.locations.map(\.name)
        equipment = setup.profile.locations.reduce(into: [:]) { $0[$1.name] = $1.equipment }
        record(.planEditOpened)
    }

    public var isEditing: Bool { saved != nil }

    /// The usual places plus any the saved setup has that aren't among them.
    public var placeOptions: [String] {
        Location.presets + places.filter { !Location.presets.contains($0) }
    }

    public var broadChoices: [BroadGoal] { BroadGoal.allCases.filter { $0.isAvailable(in: programs) } }
    public var sideChoices: [SideGoal] { SideGoal.allCases.filter { $0.isAvailable(in: programs) } }

    /// Seeds that fit the typed goal, best first.
    public var suggestions: [Program] { ProgramMatch(programs).matches(goalText) }

    public var canAdvance: Bool {
        switch page {
        case .goal: broad != nil || goalID != nil || !goalText.trimmingCharacters(in: .whitespaces).isEmpty
        case .conditions: area == nil
        case .side, .you, .minutes, .peak, .equipment: true
        case .days: !days.isEmpty
        case .places: !places.isEmpty
        }
    }

    public var isLast: Bool { page == Page.allCases.last }

    public func next() {
        guard canAdvance, let following = Page(rawValue: page.rawValue + 1) else { return }
        addSide()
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

    public func toggle(side: SideGoal) {
        sides.toggle(side)
        record(.onboardingSideGoal)
    }

    /// Adds the typed side goal, on Return or when leaving the page; it's researched later.
    public func addSide() {
        let text = sideText.trimmingCharacters(in: .whitespaces)
        sideText = ""
        guard !text.isEmpty, !typedSides.contains(text) else { return }
        typedSides.append(text)
        record(.onboardingSideGoal)
    }

    public func removeSide(_ text: String) {
        typedSides.removeAll { $0 == text }
        record(.onboardingAnswer)
    }

    /// From a "pain logged" row: straight to the pain page, its area picked when it maps to one.
    public func check(pain region: Region) {
        page = .conditions
        if let area = BodyArea(region: region) { pick(area: area) }
    }

    /// Starts triage for a sore area.
    public func pick(area: BodyArea) {
        self.area = area
        question = area.triage
        resolved = nil
        painText = ""
        flags = []
        side = .both
        record(.onboardingTriage)
    }

    public func answer(_ answer: Triage.Answer) {
        switch answer.next {
        case .goal(let text):
            resolved = text
            question = nil
        case .ask, .describe:
            question = answer.next
        }
        record(.onboardingTriage)
    }

    /// Takes the typed pain as its goal, for research.
    public func describePain() {
        let text = painText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        painText = ""
        resolved = text
        question = nil
        record(.onboardingTriage)
    }

    /// A typed side goal that reads as a pain: off the side goals and into triage, its area picked.
    public func moveToPains(_ text: String) {
        typedSides.removeAll { $0 == text }
        page = .conditions
        pick(area: BodyArea(painIn: text) ?? .other)
        if area == .other {
            painText = text
            describePain()
        }
        record(.sideMovedToPains)
    }

    public func choose(side: Side) {
        self.side = side
        record(.onboardingAnswer)
    }

    public func toggle(flag: RedFlag) {
        flags.toggle(flag)
        record(.onboardingAnswer)
    }

    /// How it affects training; adds the pain and ends its triage.
    public func choose(impact: PainImpact) {
        guard let area, let resolved else { return }
        ailments.removeAll { $0.goal == resolved }
        ailments.append(
            Ailment(
                goal: resolved, region: area.region, side: area.sided ? side : .both, impact: impact, redFlags: flags))
        closeTriage()
        record(.onboardingCondition)
    }

    /// The triage's own cancel button.
    public func cancelTriage() {
        closeTriage()
        record(.triageCancelled)
    }

    func closeTriage() {
        area = nil
        question = nil
        resolved = nil
        flags = []
    }

    /// The setup couldn't be saved; the pages stay up to try again.
    public internal(set) var unsaved = false

    /// Edit plan closed without saving.
    public func cancelled() { record(.editCancelled) }

    public func remove(ailment goal: String) {
        ailments.removeAll { $0.goal == goal }
        record(.onboardingAnswer)
    }

    public func choose(_ experience: Experience) { answer { $0.experience = experience } }
    public func choose(_ ageBand: AgeBand) { answer { $0.ageBand = ageBand } }
    public func choose(minutes: Int) { answer { $0.minutes = minutes } }
    public func choose(climbFirst: Bool) { answer { $0.climbFirst = climbFirst } }
    public func choose(detrained: Bool) { answer { $0.detrained = detrained } }

    /// Body weight a kilo up or down, 30–200 kg; unset, the first tap shows 70.
    public func adjustWeight(up: Bool) {
        answer { o in o.weightKg = o.weightKg.map { min(200, max(30, $0 + (up ? 1 : -1))) } ?? 70 }
    }

    public func clearWeight() { answer { $0.weightKg = nil } }

    /// A profile answer: set, then counted.
    func answer(_ set: (Onboarding) -> Void) {
        set(self)
        record(.onboardingAnswer)
    }
    public func track(cycle: Bool) { choose(cycle: cycle ? false : nil) }
    public func choose(cycle: Bool?) {
        self.cycle = cycle
        record(.onboardingCycle)
    }

    /// Only until a period is logged; hormonal contraception predicts nothing, so it isn't asked.
    public var asksLastPeriod: Bool {
        cycle == false && saved?.profile.cycle?.periods.isEmpty != false
    }

    public func choose(knowsLastPeriod: Bool) {
        lastPeriod = knowsLastPeriod ? lastPeriod ?? now() : nil
        record(.onboardingCycle)
    }

    public func choose(lastPeriod: Date) {
        self.lastPeriod = lastPeriod
        record(.onboardingCycle)
    }

    /// The last `Cycle.missedDays` days.
    public var lastPeriodRange: ClosedRange<Date> {
        now().addingTimeInterval(-Double(Cycle.missedDays) * 86_400)...now()
    }

    /// A peak date starts 12 weeks out.
    public func choose(peaking: Bool) {
        answer {
            $0.peak = peaking ? $0.peak ?? $0.now().addingTimeInterval(Double(Self.defaultPeakWeeks) * 7 * 86_400) : nil
        }
    }

    /// Peak dates the picker offers.
    public var peakRange: PartialRangeFrom<Date> { now().addingTimeInterval(Double(Self.minPeakWeeks) * 7 * 86_400)... }

    public func choose(peak: Date) { answer { $0.peak = peak } }

    public func toggle(_ day: Weekday) {
        days.toggle(day)
        lightDays.formIntersection(days)
        record(.onboardingAnswer)
    }

    /// A training day goes light (core, mobility, care) or back to full.
    public func toggle(light day: Weekday) {
        lightDays.toggle(day)
        record(.onboardingAnswer)
    }

    public func choose(lightMinutes: Int) { answer { $0.lightMinutes = lightMinutes } }

    public func start(on day: Weekday) -> Int { starts[day] ?? Profile.defaultStart }
    public func choose(start: Int, on day: Weekday) { answer { $0.starts[day] = start } }

    public func toggle(place: String) {
        if let k = places.firstIndex(of: place) {
            places.remove(at: k)
        } else {
            places.append(place)
            if equipment[place] == nil { equipment[place] = Equipment.defaults(for: place) }
        }
        record(.onboardingAnswer)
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
        addSide()
        let picked = [goalID].compactMap { id in programs.first { $0.id == id } }
        let typed = goalText.trimmingCharacters(in: .whitespaces)
        let main =
            broad?.goals(in: programs, makeID: makeID)
            ?? picked.map(goal) + (typed.isEmpty ? [] : [Goal(id: makeID(), text: typed, role: .primary)])
        let side =
            sideChoices.filter(sides.contains).compactMap { s in programs.first { $0.goal == s.seed } }.map {
                Goal(id: makeID(), text: $0.goal, role: .secondary, programID: $0.id)
            } + typedSides.map { Goal(id: makeID(), text: $0, role: .secondary) }
        let cares = ailments.map { $0.resolve(in: programs, makeID: makeID, now: now) }.map { (reuse($0.0), $0.1) }
        let base = BroadGoal.baseGoals(in: programs, makeID: makeID)
        let kept = saved?.profile.locations ?? []
        let locations = places.map { name in
            var place = kept.first { $0.name == name } ?? Location(id: makeID(), name: name, equipment: [])
            place.equipment = equipment(at: name)
            return place
        }
        let goals = Self.unique((main + cares.map(\.0) + side + base).map(reuse))
        let conditions = cares.compactMap { goal, condition in
            condition.map { keep($0, for: goal, now: now) } ?? healed(for: goal)
        }
        var profile =
            saved?.profile
            ?? Profile(
                ageBand: ageBand, experience: experience, days: days, minutesPerSession: minutes,
                locations: locations)
        profile.ageBand = ageBand
        profile.experience = experience
        profile.detrained = detrained
        profile.weightKg = weightKg
        // Off deletes the log: store the minimum.
        profile.cycle = cycle.map { hormonal in
            var kept = profile.cycle ?? Cycle(hormonal: hormonal)
            kept.hormonal = hormonal
            if asksLastPeriod, let lastPeriod { kept.periods = [Cycle.Period(start: lastPeriod)] }
            return kept
        }
        profile.days = days
        profile.minutesPerSession = minutes
        profile.lightDays = lightDays.intersection(days)
        profile.lightMinutes = lightMinutes
        profile.starts = starts.filter { days.contains($0.key) }
        profile.locations = locations
        let place = saved?.locationID.flatMap { id in locations.first { $0.id == id } } ?? locations.first
        record(isEditing ? .planEdited : .onboardingFinished)
        // Swaps and removals belong to the plan they were made in: a new plan starts without them.
        // Everything these pages don't ask (reminders, set offset, check-ins, answers) stays as it was.
        let samePlan = saved.map { !restart && $0.goals == goals } ?? false
        let start = Plan.monday(of: now, calendar: calendar)
        var setup = saved ?? Setup(profile: profile, goals: goals, locationID: nil, start: start)
        setup.profile = profile
        setup.goals = goals
        setup.locationID = place?.id
        setup.order = climbFirst ? [.climbing, .strength] : [.strength, .climbing]
        setup.peak = peak
        setup.conditions = conditions
        if !samePlan {
            setup.start = start
            setup.swaps = [:]
            setup.removed = []
            setup.dayEdits = []
            setup.fits = [:]
            setup.sessionPlaces = [:]
            setup.lived = []
        }
        // Places kept, unless the place itself is gone.
        let ids = Set(locations.map(\.id))
        setup.places = setup.places.filter { ids.contains($0.value) }
        setup.sessionPlaces = setup.sessionPlaces.filter { ids.contains($0.value) }
        if !isEditing { setup.weekendsAtTheCrag(makeID: makeID) }
        return setup
    }

    func goal(_ program: Program) -> Goal {
        Goal(id: makeID(), text: program.goal, role: .primary, programID: program.id)
    }

    /// One goal per Program (or text), at the highest role any answer gave it, in first-picked order.
    static func unique(_ goals: [Goal]) -> [Goal] {
        func key(_ g: Goal) -> String { g.programID?.uuidString ?? g.text }
        let best = goals.reduce(into: [String: GoalRole]()) { $0[key($1)] = min($0[key($1)] ?? $1.role, $1.role) }
        var seen = Set<String>()
        return goals.filter { seen.insert(key($0)).inserted }.map { goal in
            var goal = goal
            goal.role = best[key(goal)]!
            return goal
        }
    }

    /// A healed injury stays with its care goal: it holds the Program on its last phase.
    func healed(for goal: Goal) -> Condition? {
        saved?.conditions.first { $0.goalID == goal.id && $0.phase == .healed }
    }

    /// The saved condition for this goal keeps its id, phase and flare-up state; the answer sets the rest.
    func keep(_ condition: Condition, for goal: Goal, now: Date) -> Condition {
        guard var old = saved?.conditions.first(where: { $0.goalID == goal.id }) else {
            var condition = condition
            condition.goalID = goal.id
            return condition
        }
        if old.phase == .healed {  // hurt again: rehab starts over
            old.phase = .acute
            old.phaseSince = now
            old.followUps = []
        }
        old.region = condition.region
        old.side = condition.side
        old.redFlags = condition.redFlags
        old.tissue = condition.tissue
        old.flaring = old.flaring && condition.chronic
        old.chronic = condition.chronic
        return old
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
        pending = after(pending) { [usage] in await usage.record(event) }
    }
}
