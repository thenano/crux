import Foundation

/// Working loads: the first time an exercise runs, from the user's max test; after that, progressed from its last
/// logged sets (`RPEProgression`). Sets from a deload or an eased session can lower a load but never raise it.
public struct Loading: Sendable {
    /// The latest logged sets of one exercise.
    public struct Last: Hashable, Sendable {
        public var sets: [SetLog]
        /// False after a deload or eased session.
        public var mayIncrease: Bool

        public init(sets: [SetLog], mayIncrease: Bool) {
            self.sets = sets
            self.mayIncrease = mayIncrease
        }
    }

    public var bodyweightKg: Double?
    /// Most kg added for a 10 s two-hand hang on a 20 mm edge.
    public var hangMaxKg: Double?
    /// Heaviest one-hand lift from a 20 mm edge.
    public var liftMaxKg: Double?
    public var last: [Exercise.ID: Last]

    public init(
        bodyweightKg: Double? = nil, hangMaxKg: Double? = nil, liftMaxKg: Double? = nil, last: [Exercise.ID: Last] = [:]
    ) {
        self.bodyweightKg = bodyweightKg
        self.hangMaxKg = hangMaxKg
        self.liftMaxKg = liftMaxKg
        self.last = last
    }

    public init(profile: Profile, last: [Exercise.ID: Last]) {
        self.init(
            bodyweightKg: profile.weightKg, hangMaxKg: profile.hangMaxKg, liftMaxKg: profile.liftMaxKg, last: last)
    }

    /// Each exercise's sets from the latest session that did any of it.
    public static func last(in logs: [SessionLog], mayIncrease: (SessionLog) -> Bool) -> [Exercise.ID: Last] {
        logs.sorted { $0.date < $1.date }.reduce(into: [:]) { last, log in
            let done = log.sets.filter { !$0.skipped }
            for id in done.map(\.exerciseID).uniqued() {
                last[id] = Last(sets: done.filter { $0.exerciseID == id }, mayIncrease: mayIncrease(log))
            }
        }
    }

    /// A session's sets may raise loads unless it was eased: a weak day, a deload week or a ramp-in week.
    public static func mayIncrease(after log: SessionLog, in plan: Plan, detrained: Bool, calendar: Calendar) -> Bool {
        guard log.readiness != .weak else { return false }
        guard let at = plan.position(at: log.date, calendar: calendar) else { return true }
        return !plan.blocks[at.block].deload && !(detrained && at.index < PlanBuilder.rampWeeks)
    }

    /// Share of a tested max for `rpe`: 100 % at RPE 10, 5 % less per point, at least 70 %. Assumption, inside the
    /// 75–95 % of a 10 s max that max-hang protocols prescribe; no study gives the RPE mapping.
    static func share(_ rpe: RPE) -> Double { min(1, max(0.7, 1 - 0.05 * (10 - rpe.value))) }

    /// `item` at its working load for `variant` at `location`.
    public func load(_ item: Prescription, variant: Variant, location: Location) -> Prescription {
        var item = item
        item.load = SessionBuilder.adapt(item.load, to: variant.load, edges: location.edgesMM)
        guard let last = last[item.exerciseID], let done = last.sets.first, Self.same(done.load, item.load) else {
            item.load = start(item, addsWeight: variant.load == .weightedEdge)
            return item
        }
        var before = item
        before.load = SessionBuilder.adapt(done.load, to: variant.load, edges: location.edgesMM)
        before.dose = done.target ?? item.dose
        let next = RPEProgression(bodyweightKg: bodyweightKg, location: location, variant: variant)
            .next(after: before, logs: last.sets)
        let kept = next.decision == .increase && !last.mayIncrease ? before : next.prescription
        item.load = kept.load
        if before.dose == item.dose { item.dose = kept.dose }
        return item
    }

    /// The max test's load for a short hold or a few reps; else the Program's.
    func start(_ item: Prescription, addsWeight: Bool) -> Load {
        guard Self.tested(item.dose) else { return item.load }
        let share = Self.share(item.targetRPE)
        switch item.load {
        case .edge(let mm, _) where addsWeight:
            guard let max = hangMaxKg, let body = bodyweightKg else { return item.load }
            return .edge(mm: mm, kg: Swift.max(0, Self.rounded(share * (body + max) - body)))
        case .edgeLift(let mm, _):
            return liftMaxKg.map { .edgeLift(mm: mm, kg: Self.rounded(share * $0)) } ?? item.load
        default:
            return item.load
        }
    }

    /// Holds up to 15 s or up to 5 reps: close enough to the test to scale from it.
    static func tested(_ dose: Dose) -> Bool {
        switch dose {
        case .time(let t): t <= .seconds(15)
        case .reps(let n): n <= 5
        case .intervals: false
        }
    }

    /// To the nearest half kilo.
    static func rounded(_ kg: Double) -> Double { (kg * 2).rounded() / 2 }

    /// Both loads progress the same way.
    static func same(_ a: Load, _ b: Load) -> Bool {
        switch (a, b) {
        case (.bodyweight, .bodyweight), (.addedKg, .addedKg), (.weight, .weight), (.edge, .edge), (.band, .band),
            (.edgeLift, .edgeLift):
            true
        default: false
        }
    }
}
