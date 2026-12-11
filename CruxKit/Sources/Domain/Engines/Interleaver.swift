/// One runner step. A step with `recovery` opens a rest window; following steps with `fills` run inside it.
public struct Step: Hashable, Sendable {
    public let exerciseID: Exercise.ID
    public let set: Int
    public let side: Side
    public let dose: Dose
    public let load: Load
    public let recovery: Duration?
    public let fills: Exercise.ID?
}

public enum InterleaverError: Error, Equatable {
    case unknownExercise(Exercise.ID)
}

/// Orders a session's sets so one exercise's rest holds sets of another with disjoint regions that fit the rest.
/// Neural work goes first and is filled only with mobility or antagonist work.
public struct Interleaver: Sendable {
    public var secondsPerRep: Duration
    /// Setup time added to every filler set.
    public var transition: Duration

    public init(secondsPerRep: Duration = .seconds(3), transition: Duration = .seconds(15)) {
        self.secondsPerRep = secondsPerRep
        self.transition = transition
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
                steps += main.steps(set: number, recovery: main.item.rest)
                var budget = main.item.rest
                for f in fillers where queue[f].remaining > 0 && cost(queue[f]) <= budget {
                    budget -= cost(queue[f])
                    steps += queue[f].steps(
                        set: queue[f].item.sets - queue[f].remaining + 1, fills: main.item.exerciseID)
                    queue[f].remaining -= 1
                }
            }
            queue[m].remaining = 0
        }
        return steps
    }

    /// Time one filler set takes out of a rest window (both sides if sided).
    func cost(_ slot: Slot) -> Duration {
        let work: Duration =
            switch slot.item.dose {
            case .time(let t): t
            case .reps(let n): secondsPerRep * n
            }
        return (work + transition) * (slot.sided ? 2 : 1)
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

        var sided: Bool { exercise.sided || item.load.isOneHanded }

        func steps(set: Int, recovery: Duration? = nil, fills: Exercise.ID? = nil) -> [Step] {
            let sides: [Side] = sided ? [.left, .right] : [.both]
            return sides.enumerated().map { i, side in
                Step(
                    exerciseID: item.exerciseID, set: set, side: side, dose: item.dose, load: item.load,
                    recovery: i == sides.count - 1 ? recovery : nil, fills: fills
                )
            }
        }
    }
}
