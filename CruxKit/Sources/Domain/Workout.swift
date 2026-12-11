import Foundation

/// Runs a session's steps (from the Interleaver). Pure state machine: time is passed in, so every transition is
/// testable. Timed work ends by itself on `tick`; reps wait for `done`. A step with `recovery` opens a recovery
/// window: filler steps run inside it, then the next main step waits out what is left.
public struct Workout: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// `banked`: work already done before a pause.
        case working(started: Date, banked: Duration)
        case paused(banked: Duration)
        case resting(until: Date)
        case finished
    }

    public private(set) var steps: [Step]
    public private(set) var index = 0
    public private(set) var state: State
    /// End of the current main step's recovery, while its fillers run.
    public private(set) var recoveryUntil: Date?
    public private(set) var logs: [SetLog] = []

    public init(steps: [Step], now: Date) {
        self.steps = steps
        state = steps.isEmpty ? .finished : .working(started: now, banked: .zero)
    }

    public var current: Step? { steps.indices.contains(index) ? steps[index] : nil }

    /// Timed work or rest left; nil for reps and when finished.
    public func remaining(at now: Date) -> Duration? {
        switch state {
        case .working, .paused:
            guard let length = current?.dose.length, let elapsed = elapsed(at: now) else { return nil }
            return length - elapsed
        case .resting(let until):
            return Self.duration(from: now, to: until)
        case .finished:
            return nil
        }
    }

    /// Time into the current step's work, pauses left out; nil while resting or finished.
    public func elapsed(at now: Date) -> Duration? {
        switch state {
        case .working(let started, let banked): banked + Self.duration(from: started, to: now)
        case .paused(let banked): banked
        case .resting, .finished: nil
        }
    }

    /// Recovery left for the main step while one of its fillers runs (the bar on the filler screen).
    public func recoveryLeft(at now: Date) -> Duration? {
        recoveryUntil.map { Self.duration(from: now, to: $0) }
    }

    public mutating func tick(_ now: Date) {
        switch state {
        case .working(let started, let banked):
            guard let length = current?.dose.length, let left = remaining(at: now), left <= .zero else { return }
            complete(at: started.addingTimeInterval(Self.seconds(length - banked)), dose: current!.dose)
        case .resting(let until) where now >= until:
            recoveryUntil = nil
            state = .working(started: until, banked: .zero)
        default:
            return
        }
    }

    /// Reps done, or timed work ended early (logs the time held or the timed reps started).
    public mutating func done(_ now: Date) {
        guard case .working = state, let step = current, let elapsed = elapsed(at: now) else { return }
        complete(at: now, dose: step.dose.done(after: elapsed))
    }

    /// Skips the current step (logged as skipped) or the rest.
    public mutating func skip(_ now: Date) {
        switch state {
        case .working, .paused:
            complete(at: now, dose: current!.dose, skipped: true)
        case .resting:
            recoveryUntil = nil
            state = .working(started: now, banked: .zero)
        case .finished:
            return
        }
    }

    /// Redo the previous step (its log is removed); at the first step, restart it.
    public mutating func back(_ now: Date) {
        if index > 0 {
            index -= 1
            logs.removeLast()
        }
        recoveryUntil = nil
        state = .working(started: now, banked: .zero)
    }

    public mutating func pause(_ now: Date) {
        guard case .working(let started, let banked) = state, current?.dose.length != nil else { return }
        state = .paused(banked: banked + Self.duration(from: started, to: now))
    }

    public mutating func resume(_ now: Date) {
        guard case .paused(let banked) = state else { return }
        state = .working(started: now, banked: banked)
    }

    /// A context switch: what's left becomes `resolved` (the session rebuilt for another location), minus sets
    /// already done. Done steps and their logs stay. Work restarts on the new current step; a rest runs on.
    public mutating func replaceRemaining(with resolved: [Step], at now: Date) {
        let done = Set(steps[..<index].map(Slot.init))
        steps = Array(steps[..<index]) + resolved.filter { !done.contains(Slot($0)) }
        if current == nil {
            state = .finished
            recoveryUntil = nil
        } else if case .resting = state {
        } else {
            state = .working(started: now, banked: .zero)
        }
    }

    struct Slot: Hashable {
        let exerciseID: Exercise.ID
        let set: Int
        let side: Side
        init(_ step: Step) { (exerciseID, set, side) = (step.exerciseID, step.set, step.side) }
    }

    /// RPE, pain or a corrected load for a finished set: every side of it. Log `k` is step `k`'s.
    public mutating func amend(set: Int, of exerciseID: Exercise.ID, _ change: (inout SetLog) -> Void) {
        for k in logs.indices where steps[k].exerciseID == exerciseID && steps[k].set == set { change(&logs[k]) }
    }

    /// The first finished log of a set.
    public func log(set: Int, of exerciseID: Exercise.ID) -> SetLog? {
        logs.indices.first { steps[$0].exerciseID == exerciseID && steps[$0].set == set }.map { logs[$0] }
    }

    mutating func complete(at time: Date, dose: Dose, skipped: Bool = false) {
        let step = current!
        logs.append(
            SetLog(exerciseID: step.exerciseID, side: step.side, load: step.load, dose: dose, skipped: skipped))
        if let recovery = step.recovery { recoveryUntil = time.addingTimeInterval(Self.seconds(recovery)) }
        index += 1
        guard let next = current else {
            state = .finished
            recoveryUntil = nil
            return
        }
        if next.fills == nil, let until = recoveryUntil, until > time {
            state = .resting(until: until)
        } else {
            if next.fills == nil { recoveryUntil = nil }
            state = .working(started: time, banked: .zero)
        }
    }

    static func seconds(_ d: Duration) -> TimeInterval {
        Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    static func duration(from a: Date, to b: Date) -> Duration {
        .milliseconds(Int64((b.timeIntervalSince(a) * 1000).rounded()))
    }
}
