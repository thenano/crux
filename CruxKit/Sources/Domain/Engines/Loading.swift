import Foundation

/// Working loads. The first time an exercise runs, the Program's load is a starting guess the user corrects during the
/// workout; after that it progresses from the last logged sets (`RPEProgression`). A deload, eased or ramp-in session
/// can lower a load but never raise it. When the Program's dose or load changes (a new block), the last set's estimated
/// one-rep max sets the new load (`carry`). Rehab and mobility keep the Program's dose: their phases move them.
public struct Loading: Sendable {
    /// The latest logged sets of one exercise, skipped ones included.
    public struct Last: Hashable, Sendable {
        public var sets: [SetLog]
        /// False after a deload, eased or ramp-in session.
        public var mayIncrease: Bool
        /// The latest sessions loaded another way (with weights, when this one had none), newest first.
        var others: [Last] = []

        public init(sets: [SetLog], mayIncrease: Bool) {
            self.sets = sets
            self.mayIncrease = mayIncrease
        }

        /// How it was loaded; an edge in an older log could be either kind.
        var kinds: Set<LoadKind> {
            guard let set = sets.last else { return [] }
            if let variant = set.variant { return [variant] }
            return switch set.load {
            case .bodyweight: [.bodyweight]
            case .addedKg: [.addedKg]
            case .weight: [.weight]
            case .edge: [.edge, .weightedEdge]
            case .band: [.band]
            case .edgeLift: [.edgeLift]
            }
        }

        /// The latest session loaded as `kind`, else the latest.
        func loaded(as kind: LoadKind) -> Last {
            ([self] + others).first { $0.kinds.contains(kind) } ?? self
        }

        /// This session as the latest, after `previous`.
        func following(_ previous: Last?) -> Last {
            var latest = self
            var before = previous
            before?.others = []
            latest.others = ([before].compactMap(\.self) + (previous?.others ?? []))
                .filter { $0.kinds.isDisjoint(with: kinds) }
            return latest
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
                    .following(last[id])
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
        item.stepKg = variant.stepKg
        item.variant = variant.load
        guard !exercise.demand.isTissueDosed, let last = last[item.exerciseID]?.loaded(as: variant.load),
            let done = last.sets.last(where: { !$0.skipped }) ?? last.sets.last, Self.same(done.load, item.load)
        else { return item }
        let logged = SessionBuilder.adapt(done.load, to: variant.load, edges: location.edgesMM)
        let before = done.planned ?? Planned(dose: done.target ?? item.dose, load: item.load)
        guard before == planned else {
            let carried = Self.carry(item, from: before, done: done, logged: logged)
            item.load = Self.held(Self.rounded(carried, to: variant.stepKg), by: variant)
            return item
        }
        var shown = item
        shown.load = logged
        shown.dose = done.target ?? item.dose
        let next = RPEProgression(bodyweightKg: bodyweightKg, exercise: exercise, variant: variant, location: location)
            .next(after: shown, logs: last.sets)
        let kept = next.decision == .increase && !last.mayIncrease ? shown : next.prescription
        item.load = Self.held(kept.load, by: variant)
        item.dose = kept.dose
        return item
    }

    /// The new block's load. Weights and lifts with reps on both sides: the last set's one-rep max (Epley, with reps
    /// left in reserve from its RPE) at the new reps and target RPE. Otherwise the user's offset from the old Program
    /// load: by ratio for weights and lifts, by kg for added weight.
    static func carry(_ item: Prescription, from before: Planned, done: SetLog, logged: Load) -> Load {
        if case .reps(let was) = done.dose, case .reps(let now) = item.dose, let kg = logged.liftedKg {
            let max = kg * (1 + (Double(was) + reserve(done.rpe ?? item.targetRPE)) / 30)
            return item.load.lifting(max / (1 + (Double(now) + reserve(item.targetRPE)) / 30))
        }
        switch (item.load, before.load, logged) {
        case (.weight(let new), .weight(let was), .weight(let did)),
            (.edgeLift(_, let new), .edgeLift(_, let was), .edgeLift(_, let did)):
            return item.load.lifting(was > 0 ? new * did / was : new + did)
        case (.addedKg(let new), _, _):
            return .addedKg(new + logged.addedKg - before.load.addedKg)
        case (.edge(let mm, let new), _, _):
            return .edge(mm: mm, kg: new + logged.addedKg - before.load.addedKg)
        default:
            return item.load
        }
    }

    /// Reps left at an RPE: 10 − RPE.
    static func reserve(_ rpe: RPE) -> Double { 10 - rpe.value }

    /// Lifted and added kg to the nearest step.
    static func rounded(_ load: Load, to step: Double) -> Load {
        switch load {
        case .weight(let kg): .weight(Load.rounded(kg, to: step))
        case .edgeLift(let mm, let kg): .edgeLift(mm: mm, kg: Load.rounded(kg, to: step))
        case .addedKg(let kg): .addedKg(Load.rounded(kg, to: step))
        case .edge(let mm, let kg): .edge(mm: mm, kg: Load.rounded(kg, to: step))
        case .bodyweight, .band: load
        }
    }

    /// Without weights to hang, an edge takes no added kg.
    static func held(_ load: Load, by variant: Variant) -> Load {
        guard case .edge(let mm, let kg) = load, kg > 0, variant.load != .weightedEdge else { return load }
        return .edge(mm: mm, kg: 0)
    }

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
