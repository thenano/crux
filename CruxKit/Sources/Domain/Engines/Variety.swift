import Foundation

/// Picks one exercise per slot for each block of a Program, from the slot's exercise and its alternatives. The pick
/// holds for the block and changes from the previous block's when another fits (a slot that doesn't rotate keeps its
/// first pick for the whole plan); options the equipment allows come
/// first. Seeded per plan and goal: the same plan always gets the same picks, another plan likely different ones.
public struct Variety: Sendable {
    public let seed: UInt64

    public init(seed: UInt64) {
        self.seed = seed
    }

    /// Stable across launches: the plan's start day and the goal's id (never `hashValue`, which changes per run).
    public init(start: Date, goal: UUID) {
        let day = UInt64(bitPattern: Int64((start.timeIntervalSinceReferenceDate / 86_400).rounded(.down)))
        let fnv = goal.uuidString.utf8.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        self.init(seed: fnv ^ (day &* 0x9E37_79B9_7F4A_7C15))
    }

    /// `swaps` maps a slot to the exercise the user picked for it; it wins wherever the equipment allows it. Each pick
    /// keeps the slot's other fitting options as `alternatives`, to swap to. A pick runs at the dose a Program gives it
    /// (this one first, then `others`), else at the slot's; one of another kind of dose (reps vs timed) needs its own.
    public func apply(
        to program: Program, available: Set<Equipment>, swaps: [Exercise.ID: Exercise.ID] = [:],
        others: [Program] = []
    ) -> Program {
        var rng = SplitMix64(state: seed)
        var previous: [Set<Exercise.ID>: Exercise.ID] = [:]
        var result = program
        for p in result.phases.indices {
            result.phases[p].items = result.phases[p].items.map { item in
                let options =
                    [item.exerciseID]
                    + item.alternatives.filter { id in
                        program.exercises.first { $0.id == id }?.mode == item.dose.mode
                            || Self.dose(of: id, near: p, in: program, others: others) != nil
                    }
                let fitting = options.filter { id in
                    program.exercises.contains {
                        $0.id == id && $0.variants.contains { $0.equipment.isSubset(of: available) }
                    }
                }
                let pool = fitting.isEmpty ? [item.exerciseID] : fitting
                // Draw over every option, then walk to one that fits: losing equipment for one slot leaves the
                // other slots' draws as they were.
                let start = Int(rng.next() % UInt64(options.count))
                let order = (options[start...] + options[..<start]).filter(pool.contains)
                let drawn = order.first { $0 != previous[Set(options)] } ?? order[0]
                let held = item.rotates ? nil : previous[Set(options)]
                let picked = swaps[item.exerciseID].flatMap { pool.contains($0) ? $0 : nil } ?? held ?? drawn
                previous[Set(options)] = held ?? drawn
                var chosen = item
                chosen.slot = item.exerciseID
                chosen.exerciseID = picked
                if picked != item.exerciseID {
                    chosen.dose = Self.dose(of: picked, near: p, in: program, others: others) ?? item.dose
                }
                // Next options first, so swapping again cycles through the slot. `picked` is always from `pool`.
                let k = pool.firstIndex(of: picked)!
                chosen.alternatives = Array(pool[(k + 1)...] + pool[..<k])
                return chosen
            }
        }
        return result
    }

    /// The dose a Program gives `id` as a slot's first option: this one's block nearest `phase` (earlier on a tie),
    /// else the first of `others` that doses it.
    static func dose(of id: Exercise.ID, near phase: Int, in program: Program, others: [Program] = []) -> Dose? {
        let near = program.phases.indices.sorted { (abs($0 - phase), $0) < (abs($1 - phase), $1) }.map {
            program.phases[$0]
        }
        return (near + others.flatMap(\.phases)).lazy.compactMap { $0.items.first { $0.exerciseID == id }?.dose }
            .first
    }
}

/// Small deterministic generator (not for security), so picks can be replayed from the seed.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
