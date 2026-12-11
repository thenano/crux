import Domain
import Foundation
import Observation

/// What the workout screen shows, derived from the state machine at one instant.
public struct WorkoutScreen: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case work, filler, rest, finished }
    /// The one big button.
    public enum Primary: Equatable, Sendable { case pause, resume, done, skip }

    public var phase: Phase
    public var eyebrow: String
    public var title: String
    /// Seconds or reps left, or the rest clock.
    public var big: String
    public var detail: String
    public var side: Side
    public var primary: Primary
    /// 0…1 of the current timed work or rest.
    public var progress: Double
    public var next: String?
    public var recovery: RecoveryBar?
}

/// Recovery left for the main exercise while a filler runs.
public struct RecoveryBar: Equatable, Sendable {
    public var label: String
    public var left: String
    /// Share of the recovery still left.
    public var fraction: Double
}

/// Drives a `Workout` from the clock and the three controls, saves the session when it ends, and counts control use.
@MainActor @Observable
public final class WorkoutRunner {
    public private(set) var workout: Workout
    /// Last clock reading; observed, so the screen redraws each tick.
    public private(set) var date: Date
    /// Usage and save writes, in order; awaited by tests.
    public private(set) var pending: Task<Void, Never>?
    let sessionID: Session.ID
    let names: [Exercise.ID: String]
    let logs: any SessionLogRepository
    let usage: any UsageCounter
    let now: @Sendable () -> Date
    let makeID: @Sendable () -> UUID
    var saved = false

    public init(
        sessionID: Session.ID, steps: [Step], names: [Exercise.ID: String], logs: any SessionLogRepository,
        usage: any UsageCounter, now: @escaping @Sendable () -> Date,
        makeID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.sessionID = sessionID
        self.names = names
        self.logs = logs
        self.usage = usage
        self.now = now
        self.makeID = makeID
        let start = now()
        date = start
        workout = Workout(steps: steps, now: start)
        record(.workoutStarted)
    }

    public var screen: WorkoutScreen { screen(at: date) }

    /// Ticks until cancelled (the view's `.task`).
    public func run() async {
        repeat {
            tick()
            try? await Task.sleep(for: .milliseconds(200))
        } while !Task.isCancelled
    }

    public func tick() {
        workout.tick(read())
        finishIfDone()
    }

    func read() -> Date {
        date = now()
        return date
    }

    /// Pause or resume timed work, done for reps, skip a rest.
    public func primary() {
        let t = read()
        switch screen.primary {
        case .pause:
            workout.pause(t)
            record(.workoutPause)
        case .resume:
            workout.resume(t)
            record(.workoutResume)
        case .done:
            workout.done(t)
            record(.workoutDone)
        case .skip:
            workout.skip(t)
            record(.workoutSkip)
        }
        finishIfDone()
    }

    public func skip() {
        workout.skip(read())
        record(.workoutSkip)
        finishIfDone()
    }

    public func back() {
        workout.back(read())
        record(.workoutBack)
    }

    /// Effort for the set just finished.
    public func rate(_ rpe: RPE) {
        workout.amendLast { $0.rpe = rpe }
        record(.setRated)
    }

    func finishIfDone() {
        guard workout.state == .finished, !saved else { return }
        saved = true
        let log = SessionLog(id: makeID(), sessionID: sessionID, date: date, sets: workout.logs)
        chain { [logs] in try? await logs.save(log) }
        record(.workoutFinished)
    }

    func record(_ event: UsageEvent) {
        chain { [usage] in await usage.record(event) }
    }

    func chain(_ work: @escaping @Sendable () async -> Void) {
        pending = Task { [previous = pending] in
            await previous?.value
            await work()
        }
    }

    func screen(at t: Date) -> WorkoutScreen {
        guard let step = workout.current else {
            return WorkoutScreen(
                phase: .finished, eyebrow: "Done", title: "Session complete", big: "", detail: "", side: .both,
                primary: .done, progress: 1)
        }
        let title = name(of: step.exerciseID)
        let total = workout.steps.reduce(step.set) { $1.exerciseID == step.exerciseID ? max($0, $1.set) : $0 }
        let following = workout.steps.indices.contains(workout.index + 1) ? workout.steps[workout.index + 1] : nil
        var screen = WorkoutScreen(
            phase: step.fills == nil ? .work : .filler, eyebrow: "Set \(step.set) of \(total)", title: title, big: "",
            detail: Self.describe(step.load), side: step.side, primary: .done, progress: 0,
            next: following.map { name(of: $0.exerciseID) })
        let left = workout.remaining(at: t) ?? .zero
        switch step.dose {
        case .reps(let n):
            screen.big = "\(n)"
        case .time(let length):
            let seconds = Self.wholeSeconds(left)
            screen.big = seconds < 60 ? "\(seconds)" : Self.clock(left)
            if case .paused = workout.state { screen.primary = .resume } else { screen.primary = .pause }
            screen.progress = 1 - left / length
        }
        if case .resting = workout.state, let length = mainRecovery {
            screen.phase = .rest
            screen.eyebrow = "Up next · " + screen.eyebrow
            screen.title = "Rest"
            screen.big = Self.clock(left)
            screen.detail = ""
            screen.primary = .skip
            screen.progress = 1 - left / length
            screen.next = title
        }
        if screen.phase == .filler, let recoveryLeft = workout.recoveryLeft(at: t), let mainRecovery,
            let main = mainStep
        {
            screen.recovery = RecoveryBar(
                label: "\(name(of: main.exerciseID)) ready in", left: Self.clock(recoveryLeft),
                fraction: max(0, recoveryLeft / mainRecovery))
        }
        return screen
    }

    func name(of id: Exercise.ID) -> String { names[id] ?? id }

    /// The last main step before the current one; its recovery is the rest or filler window.
    var mainStep: Step? {
        workout.steps[..<min(workout.index, workout.steps.count)].last { $0.fills == nil }
    }

    var mainRecovery: Duration? { mainStep?.recovery }

    static func wholeSeconds(_ d: Duration) -> Int {
        max(0, Int((d / .seconds(1)).rounded(.up)))
    }

    /// m:ss, rounded up so the clock never shows 0:00 while time is left.
    static func clock(_ d: Duration) -> String {
        let s = wholeSeconds(d)
        return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
    }

    static func describe(_ load: Load) -> String {
        switch load {
        case .bodyweight: "Bodyweight"
        case .band: "Band"
        case .addedKg(let kg): signed(kg)
        case .weight(let kg): "\(number(kg)) kg"
        case .edge(let mm, let kg): kg == 0 ? "\(mm) mm" : "\(mm) mm · \(signed(kg))"
        case .edgeLift(let mm, let kg): "\(mm) mm · lift \(number(kg)) kg"
        }
    }

    static func signed(_ kg: Double) -> String {
        (kg < 0 ? "−" : "+") + "\(number(abs(kg))) kg"
    }

    static func number(_ kg: Double) -> String {
        kg == kg.rounded() ? "\(Int(kg))" : "\(kg)"
    }
}
