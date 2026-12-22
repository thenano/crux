import Foundation

/// Runs a session's steps (from the Interleaver). Pure state machine: time is passed in, so every transition is
/// testable. Timed work ends by itself on `tick`; reps wait for `done`. A step with `recovery` opens a recovery
/// window: filler steps run inside it, then the next main step waits out what is left.
public struct Workout: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// Lead-in before the first step, so the user can get on the board.
        case ready(until: Date)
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

    public init(steps: [Step], now: Date, leadIn: Duration = .zero) {
        self.steps = steps
        if steps.isEmpty {
            state = .finished
        } else if leadIn > .zero {
            state = .ready(until: now.addingTimeInterval(Self.seconds(leadIn)))
        } else {
            state = .working(started: now, banked: .zero)
        }
    }

    public var current: Step? { steps.indices.contains(index) ? steps[index] : nil }

    /// Timed work or rest left; nil for reps and when finished.
    public func remaining(at now: Date) -> Duration? {
        switch state {
        case .working, .paused:
            guard let length = current?.dose.length, let elapsed = elapsed(at: now) else { return nil }
            return length - elapsed
        case .ready(let until), .resting(let until):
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
        case .ready, .resting, .finished: nil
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
        case .ready(let until) where now >= until, .resting(let until) where now >= until:
            endRest(at: until)
        default:
            return
        }
    }

    /// `tick` after time out of the app, when nobody saw or heard the timer: at most the running hold and the rest
    /// after it end, and timed work that follows waits paused.
    public mutating func catchUp(_ now: Date) {
        let before = (index, state)
        tick(now)
        if case .resting(let until) = state, until <= now { endRest(at: now) }
        guard before != (index, state), case .working = state else { return }
        state = current?.dose.length == nil ? .working(started: now, banked: .zero) : .paused(banked: .zero)
    }

    /// Ends the session here: steps not reached are dropped.
    public mutating func end() {
        steps.removeSubrange(min(index, steps.count)...)
        state = .finished
        recoveryUntil = nil
    }

    /// Reps done, or timed work ended early (logs the time held or the timed reps started).
    public mutating func done(_ now: Date) {
        guard case .working = state, let step = current, let elapsed = elapsed(at: now) else { return }
        complete(at: now, dose: step.dose.done(after: elapsed))
    }

    /// Skips the current step (logged as skipped), the lead-in or the rest.
    public mutating func skip(_ now: Date) {
        switch state {
        case .working, .paused:
            complete(at: now, dose: current!.dose, skipped: true)
        case .ready, .resting:
            endRest(at: now)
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
        if current?.fills == nil { recoveryUntil = nil }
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

    /// RPE, pain or a corrected load for a finished set: every side of it. Log `k` is step `k`'s.
    public mutating func amend(set: Int, of exerciseID: Exercise.ID, _ change: (inout SetLog) -> Void) {
        for k in logs.indices where steps[k].exerciseID == exerciseID && steps[k].set == set { change(&logs[k]) }
    }

    /// The load a finished set was really done with: its log, and every set of the exercise still to come.
    public mutating func correct(load: Load, set: Int, of exerciseID: Exercise.ID) {
        amend(set: set, of: exerciseID) { $0.load = load }
        for k in steps.indices where k >= index && steps[k].exerciseID == exerciseID { steps[k].load = load }
    }

    /// The first finished log of a set.
    public func log(set: Int, of exerciseID: Exercise.ID) -> SetLog? {
        logs.indices.first { steps[$0].exerciseID == exerciseID && steps[$0].set == set }.map { logs[$0] }
    }

    /// A filler's side switch ends inside the main recovery, which keeps running.
    mutating func endRest(at time: Date) {
        if current?.fills == nil { recoveryUntil = nil }
        state = .working(started: time, banked: .zero)
    }

    mutating func complete(at time: Date, dose: Dose, skipped: Bool = false) {
        let step = current!
        logs.append(
            SetLog(
                exerciseID: step.exerciseID, side: step.side, load: step.load, dose: dose, skipped: skipped,
                target: step.dose, planned: step.planned, variant: step.variant))
        index += 1
        guard let next = current else {
            state = .finished
            recoveryUntil = nil
            return
        }
        if step.fills != nil, let switchRest = step.recovery {
            state = .resting(until: time.addingTimeInterval(Self.seconds(switchRest)))
            return
        }
        if let recovery = step.recovery { recoveryUntil = time.addingTimeInterval(Self.seconds(recovery)) }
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
