/// One runner step. A step with `recovery` opens a rest window; following steps with `fills` run inside it.
public struct Step: Hashable, Sendable {
    public let exerciseID: Exercise.ID
    public let set: Int
    public let side: Side
    public let dose: Dose
    /// Corrected in the workout for this and later sets.
    public internal(set) var load: Load
    public let recovery: Duration?
    public let fills: Exercise.ID?
    /// The Program's dose and load, before progression.
    public let planned: Planned?
    /// Smallest load correction.
    public let stepKg: Double
    /// How it was loaded, for the next load.
    public let variant: LoadKind?
    /// Effort and pain are worth asking about: all but mobility.
    public let rated: Bool

    public init(
        exerciseID: Exercise.ID, set: Int, side: Side, dose: Dose, load: Load, recovery: Duration?,
        fills: Exercise.ID?, planned: Planned? = nil, stepKg: Double = 1, variant: LoadKind? = nil,
        rated: Bool = true
    ) {
        self.exerciseID = exerciseID
        self.set = set
        self.side = side
        self.dose = dose
        self.load = load
        self.recovery = recovery
        self.fills = fills
        self.planned = planned
        self.stepKg = stepKg
        self.variant = variant
        self.rated = rated
    }
}

public enum InterleaverError: Error, Equatable {
    case unknownExercise(Exercise.ID)
}

/// Orders a session's sets so one exercise's rest holds sets of another with disjoint regions that fit the rest.
/// Neural work goes first and is filled only with mobility or antagonist work.
public struct Interleaver: Sendable {
    public var timing: SessionTiming

    public init(timing: SessionTiming = SessionTiming()) {
        self.timing = timing
    }

    public func steps(for items: [Prescription], library: [Exercise.ID: Exercise]) throws -> [Step] {
        var queue = try items.map { item in
            guard let exercise = library[item.exerciseID] else {
                throw InterleaverError.unknownExercise(item.exerciseID)
            }
            return Slot(item: item, exercise: exercise, remaining: item.sets)
        }
        queue = queue.filter { $0.exercise.demand == .neural } + queue.filter { $0.exercise.demand != .neural }

        var steps: [Step] = []
        for m in queue.indices where queue[m].remaining > 0 {
            let main = queue[m]
            let fillers = queue.indices.filter { $0 != m && Self.canFill(main.exercise, with: queue[$0].exercise) }
            for number in main.item.sets - main.remaining + 1...main.item.sets {
                steps += main.steps(set: number, recovery: main.item.rest, sideSwitch: timing.sideSwitch)
                var budget = main.item.rest
                for f in fillers where queue[f].remaining > 0 && cost(queue[f]) <= budget {
                    budget -= cost(queue[f])
                    steps += queue[f].steps(
                        set: queue[f].item.sets - queue[f].remaining + 1, sideSwitch: timing.sideSwitch,
                        fills: main.item.exerciseID)
                    queue[f].remaining -= 1
                }
            }
            queue[m].remaining = 0
        }
        return steps
    }

    /// Time one filler set takes out of a rest window (both sides and the switch if sided).
    func cost(_ slot: Slot) -> Duration {
        let sides = SessionTiming.sides(slot.item, slot.exercise)
        return (timing.work(slot.item.dose) + timing.transition) * sides + timing.sideSwitch * (sides - 1)
    }

    static func canFill(_ main: Exercise, with filler: Exercise) -> Bool {
        guard filler.demand != .neural, main.regions.isDisjoint(with: filler.regions) else { return false }
        guard main.demand == .neural else { return true }
        return filler.demand == .mobility || filler.regions.isSubset(of: antagonists(of: main.regions))
    }

    static func antagonists(of regions: Set<Region>) -> Set<Region> {
        let map: [Region: Set<Region>] = [.fingers: [.push], .pull: [.push], .push: [.pull]]
        return regions.reduce(into: []) { $0.formUnion(map[$1] ?? []) }
    }

    struct Slot {
        let item: Prescription
        let exercise: Exercise
        var remaining: Int

        var sided: Bool { SessionTiming.sides(item, exercise) == 2 }

        /// Sided sets rest `sideSwitch` between sides; the last side opens the main set's rest.
        func steps(
            set: Int, recovery: Duration? = nil, sideSwitch: Duration? = nil, fills: Exercise.ID? = nil
        ) -> [Step] {
            let sides: [Side] = sided ? [.left, .right] : [.both]
            return sides.enumerated().map { i, side in
                Step(
                    exerciseID: item.exerciseID, set: set, side: side, dose: item.dose, load: item.load,
                    recovery: i == sides.count - 1 ? recovery : sideSwitch, fills: fills, planned: item.planned,
                    stepKg: item.stepKg, variant: item.variant, rated: exercise.demand != .mobility)
            }
        }
    }
}
