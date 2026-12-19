import Foundation

/// Working loads. The first time an exercise runs, the Program's load is a starting guess the user corrects during the
/// workout; after that it progresses from the last logged sets (`RPEProgression`). A deload, eased or ramp-in session
/// can lower a load but never raise it. When the Program's dose or load changes (a new block), the user's offset from
/// the old one carries over instead. Rehab and mobility keep the Program's dose: their phases move them.
public struct Loading: Sendable {
    /// The latest logged sets of one exercise, skipped ones included.
    public struct Last: Hashable, Sendable {
        public var sets: [SetLog]
        /// False after a deload, eased or ramp-in session.
        public var mayIncrease: Bool

        public init(sets: [SetLog], mayIncrease: Bool) {
            self.sets = sets
            self.mayIncrease = mayIncrease
        }
    }

    public var bodyweightKg: Double?
    public var last: [Exercise.ID: Last]

    public init(bodyweightKg: Double? = nil, last: [Exercise.ID: Last] = [:]) {
        self.bodyweightKg = bodyweightKg
        self.last = last
    }

    /// Each exercise's sets from the latest session that had any of it.
    public static func last(in logs: [SessionLog], mayIncrease: (SessionLog) -> Bool) -> [Exercise.ID: Last] {
        logs.sorted { $0.date < $1.date }.reduce(into: [:]) { last, log in
            for id in log.sets.map(\.exerciseID).uniqued() {
                last[id] = Last(sets: log.sets.filter { $0.exerciseID == id }, mayIncrease: mayIncrease(log))
            }
        }
    }

    /// A session's sets may raise loads unless it was eased: a weak day, a deload or ramp-in week, or before this
    /// plan started (its weeks can't be told apart).
    public static func mayIncrease(after log: SessionLog, in plan: Plan, detrained: Bool, calendar: Calendar) -> Bool {
        guard log.readiness != .weak, log.date >= plan.start else { return false }
        guard let at = plan.position(at: log.date, calendar: calendar) else { return true }
        return !plan.blocks[at.block].deload && !(detrained && at.index < PlanBuilder.rampWeeks)
    }

    /// `item` at its working load for `exercise`'s `variant` at `location`.
    public func load(_ item: Prescription, exercise: Exercise, variant: Variant, location: Location) -> Prescription {
        var item = item
        item.load = SessionBuilder.adapt(item.load, to: variant.load, edges: location.edgesMM)
        let planned = Planned(dose: item.dose, load: item.load)
        item.planned = planned
        guard !exercise.demand.isTissueDosed, let last = last[item.exerciseID],
            let done = last.sets.last(where: { !$0.skipped }) ?? last.sets.last, Self.same(done.load, item.load)
        else { return item }
        let logged = SessionBuilder.adapt(done.load, to: variant.load, edges: location.edgesMM)
        let before = done.planned ?? Planned(dose: done.target ?? item.dose, load: item.load)
        guard before == planned else {
            item.load = Self.held(Self.carry(item.load, from: before.load, to: logged), by: variant)
            return item
        }
        var shown = item
        shown.load = logged
        shown.dose = done.target ?? item.dose
        let next = RPEProgression(bodyweightKg: bodyweightKg, location: location, variant: variant)
            .next(after: shown, logs: last.sets)
        let kept = next.decision == .increase && !last.mayIncrease ? shown : next.prescription
        item.load = Self.held(kept.load, by: variant)
        item.dose = kept.dose
        return item
    }

    /// `load`, moved as far from the Program as the user had moved from `old`: by the same ratio for weights and
    /// lifts, by the same kg for added weight.
    static func carry(_ load: Load, from old: Load, to logged: Load) -> Load {
        switch (load, old, logged) {
        case (.weight(let new), .weight(let was), .weight(let did)):
            .weight(scaled(new, was, did))
        case (.edgeLift(let mm, let new), .edgeLift(_, let was), .edgeLift(_, let did)):
            .edgeLift(mm: mm, kg: scaled(new, was, did))
        case (.addedKg(let new), _, _):
            .addedKg(new + logged.addedKg - old.addedKg)
        case (.edge(let mm, let new), _, _):
            .edge(mm: mm, kg: new + logged.addedKg - old.addedKg)
        default:
            load
        }
    }

    static func scaled(_ new: Double, _ was: Double, _ did: Double) -> Double {
        max(0, rounded(was > 0 ? new * did / was : new + did))
    }

    /// Without weights to hang, an edge takes no added kg.
    static func held(_ load: Load, by variant: Variant) -> Load {
        guard case .edge(let mm, let kg) = load, kg > 0, variant.load != .weightedEdge else { return load }
        return .edge(mm: mm, kg: 0)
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
