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

/// RPE autoregulation: easy → harder, on target → hold, missed or RPE ≥ 9.5 → easier, pain → freeze.
public struct RPEProgression: ProgressionStrategy {
    public var bodyweightKg: Double?
    public var up: Double
    public var down: Double
    /// Smallest load change.
    public var incrementKg: Double

    public init(bodyweightKg: Double? = nil, up: Double = 0.025, down: Double = 0.075, incrementKg: Double = 0.5) {
        self.bodyweightKg = bodyweightKg
        self.up = up
        self.down = down
        self.incrementKg = incrementKg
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
        let rpes = logs.compactMap(\.rpe?.value)
        let missed = logs.contains { $0.skipped || Self.short($0.dose, of: rx.dose) }
        if missed || rpes.contains(where: { $0 >= 9.5 }) { return .decrease }
        guard !rpes.isEmpty, rpes.reduce(0, +) / Double(rpes.count) <= rx.targetRPE.value - 1 else { return .hold }
        return .increase
    }

    static func short(_ done: Dose, of target: Dose) -> Bool {
        switch (done, target) {
        case (.reps(let d), .reps(let t)): d < t
        case (.time(let d), .time(let t)): d < t
        default: false
        }
    }

    func adjust(_ rx: inout Prescription, harder: Bool) {
        let pct = harder ? up : down
        switch rx.load {
        case .kg(let kg):
            let base = abs(kg) + (bodyweightKg ?? 0)
            let step = max(incrementKg, (base * pct / incrementKg).rounded() * incrementKg)
            rx.load = .kg(kg + (harder ? step : -step))
        case .edgeMM(let mm):
            rx.load = .edgeMM(harder ? max(1, mm - 1) : mm + max(1, Int((Double(mm) * pct).rounded())))
        case .bodyweight:
            rx.dose = Self.scale(rx.dose, harder: harder, pct: pct)
        }
    }

    /// Bodyweight work progresses by dose: ±1 rep or ±pct time (≥ 1 s).
    static func scale(_ dose: Dose, harder: Bool, pct: Double) -> Dose {
        switch dose {
        case .reps(let n):
            return .reps(max(1, n + (harder ? 1 : -1)))
        case .time(let t):
            let seconds = Double(t.components.seconds)
            let step = max(1, (seconds * pct).rounded())
            return .time(.seconds(max(1, seconds + (harder ? step : -step))))
        }
    }
}
