import Foundation

/// What onboarding collects and Settings changes: the profile, goals, and the location sessions are built for.
public struct Setup: Hashable, Codable, Sendable {
    public var profile: Profile
    public var goals: [Goal]
    /// Sticky: every session uses it until the user picks another.
    public var locationID: Location.ID?
    public var start: Date
    /// Exercises the user swapped in, by slot (see `Variety`); kept for the whole plan.
    public var swaps: [Exercise.ID: Exercise.ID]
    /// Slots the user removed from the plan, until restored.
    public var removed: Set<Exercise.ID>
    /// Which session part runs first; strength by default.
    public var order: [SessionPart]
    /// Sessions that ran over the user's length, kept whole or trimmed to fit.
    public var fits: [Session.ID: Fit]
    /// The date to peak by; the plan's length follows it.
    public var peak: Date?
    /// Where each weekday trains, when not the main place (`locationID`).
    public var places: [Weekday: Location.ID]
    /// One session somewhere else, this time only.
    public var sessionPlaces: [Session.ID: Location.ID]
    /// What limits training, now or (chronic) when it flares up.
    public var conditions: [Condition]
    /// When the user last answered a "pain logged, check it?" row, per region.
    public var painChecked: [Region: Date]
    /// Sets added to every exercise outside rehab (post-session amount answers).
    public var sets: Int
    /// When the user last answered a volume suggestion; only later answers count.
    public var volumeAsked: Date
    /// "How do you feel?" answers, per planned session.
    public var readiness: [Session.ID: Readiness]

    public init(
        profile: Profile, goals: [Goal], locationID: Location.ID?, start: Date, swaps: [Exercise.ID: Exercise.ID] = [:],
        removed: Set<Exercise.ID> = [], order: [SessionPart] = SessionPart.allCases, peak: Date? = nil,
        conditions: [Condition] = []
    ) {
        self.conditions = conditions
        painChecked = [:]
        sets = 0
        volumeAsked = .distantPast
        readiness = [:]
        self.peak = peak
        places = [:]
        sessionPlaces = [:]
        self.order = order
        fits = [:]
        self.profile = profile
        self.goals = goals
        self.locationID = locationID
        self.start = start
        self.swaps = swaps
        self.removed = removed
    }

    enum CodingKeys: String, CodingKey {
        case profile, goals, locationID, start, swaps, removed, order, fits, peak, places, sessionPlaces, conditions,
            painChecked, sets, volumeAsked, readiness
    }

    /// Setups saved before swaps and removals existed decode with none.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profile = try c.decode(Profile.self, forKey: .profile)
        goals = try c.decode([Goal].self, forKey: .goals)
        locationID = try c.decodeIfPresent(Location.ID.self, forKey: .locationID)
        start = try c.decode(Date.self, forKey: .start)
        swaps = try c.decodeIfPresent([Exercise.ID: Exercise.ID].self, forKey: .swaps) ?? [:]
        removed = try c.decodeIfPresent(Set<Exercise.ID>.self, forKey: .removed) ?? []
        order = try c.decodeIfPresent([SessionPart].self, forKey: .order) ?? SessionPart.allCases
        fits = try c.decodeIfPresent([Session.ID: Fit].self, forKey: .fits) ?? [:]
        peak = try c.decodeIfPresent(Date.self, forKey: .peak)
        places = try c.decodeIfPresent([Weekday: Location.ID].self, forKey: .places) ?? [:]
        sessionPlaces = try c.decodeIfPresent([Session.ID: Location.ID].self, forKey: .sessionPlaces) ?? [:]
        conditions = try c.decodeIfPresent([Condition].self, forKey: .conditions) ?? []
        painChecked = try c.decodeIfPresent([Region: Date].self, forKey: .painChecked) ?? [:]
        sets = try c.decodeIfPresent(Int.self, forKey: .sets) ?? 0
        volumeAsked = try c.decodeIfPresent(Date.self, forKey: .volumeAsked) ?? .distantPast
        readiness = try c.decodeIfPresent([Session.ID: Readiness].self, forKey: .readiness) ?? [:]
    }

    /// Whole weeks from the start to the peak, 4 to 52; nil without a peak.
    public var weeks: Int? {
        peak.map { min(52, max(4, Int((($0.timeIntervalSince(start)) / (7 * 86_400)).rounded(.up)))) }
    }

    public var location: Location? {
        profile.locations.first { $0.id == locationID } ?? profile.locations.first
    }

    /// Where `session` trains: its one-off place, else its weekday's, else the main place.
    public func location(for session: Session) -> Location? {
        let id = sessionPlaces[session.id] ?? places[session.day]
        return profile.locations.first { $0.id == id } ?? location
    }

    /// Training days whose place is a crag: they warm up, then climb outside.
    public var cragDays: Set<Weekday> {
        profile.days.filter { location(for: Session(id: UUID(), day: $0, items: []))?.isCrag == true }
    }

    /// Weekends at the crag: adds a Crag place if there's none and puts Saturday and Sunday there.
    public mutating func weekendsAtTheCrag(makeID: () -> UUID) {
        let weekend = profile.days.intersection([.saturday, .sunday])
        guard !weekend.isEmpty else { return }
        let crag =
            profile.locations.first(where: \.isCrag)
            ?? {
                let place = Location(
                    id: makeID(), name: Location.crag, equipment: Equipment.defaults(for: Location.crag))
                profile.locations.append(place)
                return place
            }()
        for day in weekend { places[day] = crag.id }
    }

    public mutating func use(_ id: Location.ID) {
        locationID = id
    }

    /// A place (the main one by default) turns out not to have `item`.
    public mutating func lacks(_ item: Equipment, at place: Location.ID? = nil) {
        guard let id = place ?? location?.id, let k = profile.locations.firstIndex(where: { $0.id == id }) else {
            return
        }
        profile.locations[k].equipment.remove(item)
    }

    /// Everything the user has at any place they train, household items included.
    public var equipment: Set<Equipment> { Set(profile.locations.flatMap(\.equipment)).union(Equipment.everyday) }

    /// What a researcher is told about a typed goal: no conditions (health sharing isn't opted into), and the
    /// equipment of every place the user trains.
    public func researchRequest(for goal: Goal) -> ResearchRequest {
        .deidentified(
            goal: goal.text, profile: profile, conditions: [],
            equipment: Set(profile.locations.flatMap(\.equipment)), shareHealth: false)
    }

    /// A pain goal (rehab or care): its text is health data, so it leaves only with the user's consent and never
    /// in AI plan feedback.
    public func isHealth(_ goal: Goal) -> Bool { [.rehab, .maintenance].contains(goal.role) }

    /// Goals as the plan runs them: care for a chronic condition that's flaring up runs as rehab until it settles.
    public var planned: [Goal] {
        let flaring = Set(conditions.filter { $0.chronic && $0.isActive }.compactMap(\.goalID))
        return goals.map { goal in
            var goal = goal
            if flaring.contains(goal.id) { goal.role = .rehab }
            return goal
        }
    }

    /// Something limits training now: rehab goals or an active condition.
    public var limited: Bool { planned.contains { $0.role == .rehab } || conditions.contains(where: \.isActive) }

    /// Regions limited now: those rehab goals treat, and active conditions'. Kept on device: research results are
    /// filtered against them locally.
    public func injuredRegions(in programs: [Program]) -> Set<Region> {
        let rehab = Set(planned.filter { $0.role == .rehab }.compactMap(\.programID))
        return Set(
            programs.filter { rehab.contains($0.id) }.flatMap(\.exercises).filter { $0.demand == .rehab }
                .flatMap(\.regions)
        ).union(conditions.filter(\.isActive).map(\.region))
    }

    /// Regions with pain past the OK line (> 3/10) logged since last checked, where no condition is: each asks to
    /// go through triage. Quiet chronic conditions ask about a flare-up instead.
    public func newPains(in logs: [SessionLog], exercises: [Exercise.ID: Exercise]) -> [Region] {
        let covered = Set(conditions.map(\.region))
        let regions = logs.flatMap { log in
            log.sets.filter { ($0.pain?.value ?? 0) > 3 }.flatMap { set in
                (exercises[set.exerciseID]?.regions ?? []).filter { log.date > painChecked[$0] ?? .distantPast }
            }
        }
        return Set(regions).subtracting(covered).sorted()
    }

    /// In rehab: tendon and pulley conditions that progress through phases.
    var rehabbing: [Condition] { conditions.filter { $0.isActive && !$0.chronic } }

    /// Sessions since `condition`'s phase began that trained its region: date and highest pain there.
    func sessions(for condition: Condition, in logs: [SessionLog], exercises: [Exercise.ID: Exercise]) -> [(
        date: Date, pain: Int
    )] {
        logs.filter { $0.date > condition.phaseStart }.sorted { $0.date < $1.date }.compactMap { log in
            let sets = log.sets.filter { exercises[$0.exerciseID]?.regions.contains(condition.region) == true }
            return sets.isEmpty ? nil : (log.date, sets.map { $0.pain?.value ?? 0 }.max()!)
        }
    }

    /// Conditions to ask "since last session?" about: a session trained the region at least 12 h ago (the pain model's
    /// "settled by next morning") and hasn't been answered for.
    public func followUpsDue(in logs: [SessionLog], exercises: [Exercise.ID: Exercise], now: Date) -> [Condition] {
        rehabbing.filter { condition in
            let answered = condition.followUps?.last?.date ?? condition.phaseStart
            return sessions(for: condition, in: logs, exercises: exercises).contains {
                $0.date > answered && now.timeIntervalSince($0.date) >= 12 * 3_600
            }
        }
    }

    /// Phase suggestions, each once per new session after the last answer.
    public func rehabAdvice(in logs: [SessionLog], exercises: [Exercise.ID: Exercise], now: Date) -> [(
        condition: Condition, advice: RehabAdvice
    )] {
        rehabbing.compactMap { condition in
            let sessions = sessions(for: condition, in: logs, exercises: exercises)
            guard let last = sessions.last, last.date > condition.advised ?? .distantPast else { return nil }
            let followUps = condition.followUps ?? []
            let worse = followUps.filter { $0.trend == .worse && now.timeIntervalSince($0.date) <= 14 * 86_400 }
            let days = Int(now.timeIntervalSince(condition.phaseStart) / 86_400)
            return RehabRule().advise(
                condition, sessions: sessions.map(\.pain), followUps: followUps.map(\.trend), days: days,
                recentWorse: worse.count
            ).map { (condition, $0) }
        }
    }

    public mutating func followUp(_ id: Condition.ID, _ trend: Trend, now: Date) {
        guard let k = conditions.firstIndex(where: { $0.id == id }) else { return }
        conditions[k].followUps = (conditions[k].followUps ?? []) + [FollowUp(date: now, trend: trend)]
    }

    /// A phase suggestion answered: applied moves the phase (a new one starts its own count), either way it waits for
    /// the next session.
    public mutating func answer(_ id: Condition.ID, _ advice: RehabAdvice, apply: Bool, now: Date) {
        guard let k = conditions.firstIndex(where: { $0.id == id }) else { return }
        conditions[k].advised = now
        guard apply, advice != .clinician else { return }
        let phase = conditions[k].phase
        conditions[k].phase = advice == .advance ? phase.next : phase.previous
        conditions[k].phaseSince = now
        conditions[k].followUps = []
    }

    /// Quiet chronic conditions with pain logged on their region since last asked: is it flaring up?
    public func flareUps(in logs: [SessionLog], exercises: [Exercise.ID: Exercise]) -> [Condition] {
        conditions.filter { condition in
            condition.isDormant
                && logs.contains { log in
                    log.date > condition.since
                        && log.sets.contains {
                            $0.pain.map { $0.value > 0 } == true
                                && exercises[$0.exerciseID]?.regions.contains(condition.region) == true
                        }
                }
        }
    }

    /// The user's answer about a chronic condition: flaring (or not), or settled again.
    public mutating func answer(_ id: Condition.ID, flaring: Bool, now: Date) {
        guard let k = conditions.firstIndex(where: { $0.id == id }) else { return }
        conditions[k].flaring = flaring
        conditions[k].since = now
    }

    /// Each pain answer as onboarding shows it: care goals and rehab goals, with their conditions.
    public var ailments: [Ailment] {
        goals.filter { [.rehab, .maintenance].contains($0.role) }.map { goal in
            let condition = conditions.first { $0.goalID == goal.id }
            let impact: PainImpact =
                goal.role == .rehab ? .limits : condition?.chronic == true ? .chronic : .improve
            return Ailment(
                goal: goal.text, region: condition?.region, side: condition?.side ?? .both, impact: impact,
                redFlags: condition?.redFlags ?? [])
        }
    }

    /// An approved researched Program now serves its goal.
    public mutating func adopt(_ program: Program, for goalID: Goal.ID) {
        guard let k = goals.firstIndex(where: { $0.id == goalID }) else { return }
        goals[k].programID = program.id
    }
}

/// Where the Setup is kept (Repository pattern).
public protocol SetupRepository: Sendable {
    func setup() async throws -> Setup?
    func save(_ setup: Setup) async throws
    func deleteAll() async throws
}
