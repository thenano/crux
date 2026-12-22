public enum ProgressionDecision: Sendable, Equatable {
    case increase, hold, decrease
    /// Pain over the threshold: load frozen, rehab takes over.
    case freeze
}

public struct Progression: Sendable, Equatable {
    public let decision: ProgressionDecision
    public let prescription: Prescription
}

/// Next prescription from the last session's logs (Strategy).
public protocol ProgressionStrategy: Sendable {
    func next(after prescription: Prescription, logs: [SetLog]) -> Progression
}

/// RPE autoregulation, judged by the hardest rated set: easy (a point or more under target) → harder, on target → hold,
/// missed or RPE ≥ 9.5 → easier, pain → freeze.
/// Edge hangs change added kg; without weights, the next available edge; with none left, the hang time.
public struct RPEProgression: ProgressionStrategy {
    public var bodyweightKg: Double?
    public var up: Double
    public var down: Double
    /// Smallest load change.
    public var incrementKg: Double
    /// Edge depths on hand. Used when weight can't be added.
    public var edgesMM: [Int]
    public var addsWeight: Bool

    public init(
        bodyweightKg: Double? = nil, up: Double = 0.025, down: Double = 0.075, incrementKg: Double = 0.5,
        edgesMM: [Int] = [], addsWeight: Bool = true
    ) {
        self.bodyweightKg = bodyweightKg
        self.up = up
        self.down = down
        self.incrementKg = incrementKg
        self.edgesMM = edgesMM
        self.addsWeight = addsWeight
    }

    /// Strategy for an exercise, the variant chosen for it and a location's edges.
    public init(bodyweightKg: Double?, exercise: Exercise, variant: Variant, location: Location) {
        self.init(
            bodyweightKg: bodyweightKg, up: exercise.increase, incrementKg: variant.stepKg, edgesMM: location.edgesMM,
            addsWeight: variant.load == .weightedEdge)
    }

    public func next(after prescription: Prescription, logs: [SetLog]) -> Progression {
        let decision = decide(prescription, logs)
        var next = prescription
        switch decision {
        case .increase: adjust(&next, harder: true)
        case .decrease: adjust(&next, harder: false)
        case .hold, .freeze: break
        }
        return Progression(decision: decision, prescription: next)
    }

    func decide(_ rx: Prescription, _ logs: [SetLog]) -> ProgressionDecision {
        guard !logs.isEmpty else { return .hold }
        if logs.contains(where: { !($0.pain?.isAcceptable ?? true) }) { return .freeze }
        if logs.contains(where: { $0.skipped || Self.short($0.dose, of: rx.dose) }) { return .decrease }
        guard let hardest = logs.compactMap(\.rpe?.value).max() else { return .hold }
        if hardest >= 9.5 { return .decrease }
        return hardest <= rx.targetRPE.value - 1 ? .increase : .hold
    }

    static func short(_ done: Dose, of target: Dose) -> Bool {
        switch (done, target) {
        case (.reps(let d), .reps(let t)): d < t
        case (.time(let d), .time(let t)): d < t
        case (.intervals(let d, _, _), .intervals(let t, _, _)): d < t
        default: false
        }
    }

    /// External kg moved by one step, never below zero.
    func lifted(_ kg: Double, harder: Bool, pct: Double) -> Double {
        max(0, kg + step(kg, harder: harder, pct: pct))
    }

    func adjust(_ rx: inout Prescription, harder: Bool) {
        let pct = harder ? up : down
        switch rx.load {
        case .addedKg(let kg):
            rx.load = .addedKg(shift(kg, harder: harder, pct: pct))
        case .weight(let kg):
            rx.load = .weight(lifted(kg, harder: harder, pct: pct))
        case .edge(let mm, let kg) where addsWeight:
            rx.load = .edge(mm: mm, kg: shift(kg, harder: harder, pct: pct))
        case .edge(let mm, let kg):
            let size = harder ? edgesMM.filter { $0 < mm }.max() : edgesMM.filter { $0 > mm }.min()
            if let size {
                rx.load = .edge(mm: size, kg: kg)
            } else {
                rx.dose = Self.scale(rx.dose, harder: harder, pct: pct)
            }
        case .edgeLift(let mm, let kg):
            rx.load = .edgeLift(mm: mm, kg: lifted(kg, harder: harder, pct: pct))
        case .bodyweight, .band:
            rx.dose = Self.scale(rx.dose, harder: harder, pct: pct)
        }
    }

    /// Added kg ± pct of system mass (body + added).
    func shift(_ kg: Double, harder: Bool, pct: Double) -> Double {
        kg + step(abs(kg) + (bodyweightKg ?? 0), harder: harder, pct: pct)
    }

    /// ± pct of `base`, rounded to the increment, at least one increment.
    func step(_ base: Double, harder: Bool, pct: Double) -> Double {
        let size = max(incrementKg, Load.rounded(base * pct, to: incrementKg))
        return harder ? size : -size
    }

    /// Bodyweight and band work progresses by dose: ±1 rep (timed or not) or ±pct time (≥ 1 s).
    static func scale(_ dose: Dose, harder: Bool, pct: Double) -> Dose {
        switch dose {
        case .reps(let n):
            return .reps(max(1, n + (harder ? 1 : -1)))
        case .time(let t):
            let seconds = Double(t.components.seconds)
            let step = max(1, (seconds * pct).rounded())
            return .time(.seconds(max(1, seconds + (harder ? step : -step))))
        case .intervals(let reps, let on, let off):
            return .intervals(reps: max(1, reps + (harder ? 1 : -1)), on: on, off: off)
        }
    }
}
