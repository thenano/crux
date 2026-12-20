import Domain
import Foundation
import Observation

/// What the workout screen shows, derived from the state machine at one instant.
public struct WorkoutScreen: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case work, filler, rest, finished }
    /// The one big button.
    public enum Primary: Equatable, Sendable { case pause, resume, done, skip }

    public var phase: Phase
    /// Set number of the current or upcoming step.
    public var eyebrow: String
    /// Current or upcoming exercise; stays put through its rests.
    public var title: String
    /// Above the big number: Go, On, Off, Rest, Switch, Reps.
    public var label: String
    /// Seconds left in the current hold or rest, or the reps to do.
    public var big: String
    public var detail: String
    public var side: Side
    public var primary: Primary
    /// 0…1 of the current hold, pause or rest.
    public var progress: Double
    /// Rest colours: rests, side switches, interval pauses.
    public var resting: Bool
    public var next: Upcoming?
    public var recovery: RecoveryBar?
    /// The set just done, rateable during its rest.
    public var rating: SetRating?
    /// Time left on what `big` counts down; nil for reps.
    public var left: Duration?
    /// The interval rep running, so each hold and pause gets its own tone.
    public var rep: Int?
    /// Cues and video for the exercise in `title`; nil when there are none.
    public var howTo: HowTo?

    /// A skippable rest counting down `left` of `length`.
    mutating func count(down label: String, left: Duration, of length: Duration) {
        phase = .rest
        self.label = label
        big = Format.countdown(left)
        self.left = left
        primary = .skip
        progress = WorkoutRunner.fraction(1 - left / length)
        resting = true
    }
}

public struct SetRating: Equatable, Sendable {
    public var set: Int
    public var rpe: RPE?
    public var pain: Pain?
    /// The set's load, when it can be corrected (not bodyweight or band).
    public var load: Load? = nil
}

/// The next different exercise, and whether it runs inside the current rest.
public struct Upcoming: Equatable, Sendable {
    public var label: String
    public var name: String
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
public final class WorkoutRunner: Identifiable {
    public private(set) var workout: Workout
    /// Last clock reading; observed, so the screen redraws each tick.
    public private(set) var date: Date
    /// Usage and save writes, in order; awaited by tests.
    public private(set) var pending: Task<Void, Never>?
    let sessionID: Session.ID
    let place: String?
    let readiness: Readiness?
    let names: [Exercise.ID: String]
    /// Each exercise's cues and video.
    let howTo: [Exercise.ID: HowTo]
    /// The how-to sheet open over the workout.
    public var shownHowTo: HowTo?
    let logs: any SessionLogRepository
    let usage: any UsageCounter
    let now: @Sendable () -> Date
    let makeID: @Sendable () -> UUID
    let cues: (any CuePlayer)?
    let live: (any LivePresenter)?
    var liveKey = ""
    /// Identity of the last cue played; observed so the view can pair it with a haptic.
    public private(set) var cueKey = ""
    let started: Date
    let leadIn: Duration
    /// Saved as soon as the last step ends; the post-session answers then update it.
    public private(set) var session: SessionLog?
    /// The post-session screen was saved; the app dismisses the workout.
    public private(set) var closed = false

    public init(
        sessionID: Session.ID, steps: [Step], names: [Exercise.ID: String], howTo: [Exercise.ID: HowTo] = [:],
        logs: any SessionLogRepository,
        usage: any UsageCounter, now: @escaping @Sendable () -> Date,
        makeID: @escaping @Sendable () -> UUID = UUID.init, cues: (any CuePlayer)? = nil,
        live: (any LivePresenter)? = nil, leadIn: Duration = .zero, place: String? = nil, readiness: Readiness? = nil
    ) {
        self.readiness = readiness
        self.place = place
        self.cues = cues
        self.live = live
        self.sessionID = sessionID
        self.names = names
        self.howTo = howTo
        self.logs = logs
        self.usage = usage
        self.now = now
        self.makeID = makeID
        self.leadIn = leadIn
        let start = now()
        started = start
        date = start
        workout = Workout(steps: steps, now: start, leadIn: leadIn)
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
        cue()
        showLive()
    }

    /// Updates the lock screen when the phase changes or the timer stops or starts; it counts down by itself.
    func showLive() {
        guard let state = liveState(at: date) else { return }
        let key = "\(cueKey)|\(state.ends == nil)|\(state.big)"
        guard key != liveKey else { return }
        liveKey = key
        live?.show(state)
    }

    /// Takes the Live Activity down when the workout is closed before the end.
    public func endLive() {
        live?.show(nil)
        liveKey = ""
    }

    /// What the Live Activity shows now; nil when finished.
    public func liveState(at t: Date) -> LiveState? {
        let screen = screen(at: t)
        guard screen.phase != .finished else { return nil }
        var paused = false
        if case .paused = workout.state { paused = true }
        let ends = paused ? nil : screen.left.map { t.addingTimeInterval($0 / .seconds(1)) }
        return LiveState(
            title: screen.title, label: screen.label, big: ends == nil ? screen.big : "", detail: screen.detail,
            from: t, ends: ends, resting: screen.resting)
    }

    /// Plays the cue for now unless it was already played.
    func cue() {
        guard let (key, cue) = cueEvent(at: date), key != cueKey else { return }
        cueKey = key
        cues?.play(cue)
    }

    /// Go when work (or a rep) starts, stop when a rest starts, a count in a rest's last 3 s.
    func cueEvent(at t: Date) -> (String, Cue)? {
        let screen = screen(at: t)
        guard screen.phase != .finished else { return nil }
        // Not the detail line: a load corrected in a rest changes it, and must not replay the tone.
        let base = "\(workout.index)|\(screen.label)|\(screen.rep ?? 0)"
        if screen.resting, let n = Int(screen.big), (1...3).contains(n) { return ("\(base)|\(n)", .count(n)) }
        if case .ready = workout.state { return nil }
        return (base, screen.resting ? .stop : .go)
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

    /// Effort for the set whose rest is running.
    public func rate(_ rpe: RPE) {
        guard let set = rateable else { return }
        workout.amend(set: set.set, of: set.exerciseID) { $0.rpe = rpe }
        record(.setRated)
    }

    /// Pain during the set whose rest is running.
    public func reportPain(_ pain: Pain) {
        askingPain = false
        guard let set = rateable else { return }
        workout.amend(set: set.set, of: set.exerciseID) { $0.pain = pain }
        record(.painReported)
    }

    /// The load the set whose rest is running was really done with, one step up or down; later sets follow.
    public func correct(heavier: Bool) {
        guard let set = rateable,
            let load = workout.log(set: set.set, of: set.exerciseID)?.load.stepped(up: heavier, by: set.stepKg)
        else { return }
        workout.correct(load: load, set: set.set, of: set.exerciseID)
        record(.loadCorrected)
    }

    public func heavier() { correct(heavier: true) }
    public func lighter() { correct(heavier: false) }

    /// The title's how-to sheet, for the exercise on screen. The timer keeps running behind it.
    public func openHowTo() {
        guard let howTo = screen.howTo else { return }
        shownHowTo = howTo
        record(.cuesOpened)
    }

    /// The pain scale replaces the effort row until a level is picked.
    public private(set) var askingPain = false

    public func togglePain() { askingPain.toggle() }

    public func rate(level: Int) { rate(RPE(Double(level))) }

    public func reportPain(level: Int) { reportPain(Pain(level)) }

    /// The main set whose rest is running, unless it was skipped or only one side is done.
    var rateable: Step? {
        guard case .resting = workout.state, restOwner?.fills == nil, let main = mainStep,
            let current = workout.current,
            current.exerciseID != main.exerciseID || current.set != main.set,
            let log = workout.log(set: main.set, of: main.exerciseID), !log.skipped
        else { return nil }
        return main
    }

    func finishIfDone() {
        guard workout.state == .finished, session == nil else { return }
        let log = SessionLog(
            id: makeID(), sessionID: sessionID, date: date, sets: workout.logs, place: place,
            minutes: Int(date.timeIntervalSince(started) / 60), readiness: readiness)
        session = log
        live?.show(nil)
        chain { [logs] in try? await logs.save(log) }
        record(.workoutFinished)
    }

    /// Whole minutes from start to finish, and sets not skipped.
    public var summary: (minutes: Int, sets: Int)? {
        session.map { (Int($0.date.timeIntervalSince(started) / 60), $0.sets.filter { !$0.skipped }.count) }
    }

    /// 1–5 feel scale.
    public func feel(_ value: Int) {
        session?.enjoyment = value
        record(.sessionFeel)
    }

    public func amount(_ value: VolumeFeel) {
        session?.volume = value
        record(.sessionAmount)
    }

    /// Index into `VolumeFeel.allCases`, for the chip row.
    public func amount(index: Int) { amount(VolumeFeel.allCases[index]) }

    public func save() {
        guard let log = session else { return }
        chain { [logs] in try? await logs.save(log) }
        record(.sessionSaved)
        closed = true
    }

    func record(_ event: UsageEvent) {
        chain { [usage] in await usage.record(event) }
    }

    func chain(_ work: @escaping @Sendable () async -> Void) {
        pending = after(pending, work)
    }

    /// Pure in `t`, so the view can redraw it every frame for a continuous ring.
    public func screen(at t: Date) -> WorkoutScreen {
        guard let step = workout.current else {
            return WorkoutScreen(
                phase: .finished, eyebrow: "Done", title: "Session complete", label: "", big: "", detail: "",
                side: .both, primary: .done, progress: 1, resting: false)
        }
        let total = workout.steps.reduce(step.set) { $1.exerciseID == step.exerciseID ? max($0, $1.set) : $0 }
        var screen = WorkoutScreen(
            phase: step.fills == nil ? .work : .filler, eyebrow: "Set \(step.set) of \(total)",
            title: name(of: step.exerciseID), label: "Reps", big: "", detail: Format.describe(step.load),
            side: step.side,
            primary: .done, progress: 0, resting: false, next: upcoming(after: step),
            howTo: howTo[step.exerciseID].flatMap { $0.isEmpty ? nil : $0 })
        if case .ready = workout.state {
            screen.count(down: "Get ready", left: workout.remaining(at: t)!, of: leadIn)
            return screen
        }
        if case .resting = workout.state, let owner = restOwner, let length = owner.recovery {
            let switching = owner.exerciseID == step.exerciseID && owner.set == step.set
            screen.count(down: switching ? "Switch" : "Rest", left: workout.remaining(at: t)!, of: length)
            if switching { screen.detail = Self.side(step.side) }
            screen.recovery = recoveryBar(for: step, at: t)
            screen.rating = rateable.flatMap { set in
                workout.log(set: set.set, of: set.exerciseID).map {
                    SetRating(
                        set: set.set, rpe: $0.rpe, pain: $0.pain, load: $0.load.adjustable ? $0.load : nil
                    )
                }
            }
            return screen
        }
        if case .reps(let n) = step.dose { screen.big = "\(n)" }
        if let length = step.dose.length, let elapsed = workout.elapsed(at: t) {
            if case .paused = workout.state { screen.primary = .resume } else { screen.primary = .pause }
            screen.label = "Go"
            screen.big = Format.countdown(length - elapsed)
            screen.left = length - elapsed
            screen.progress = Self.fraction(elapsed / length)
            if let interval = step.dose.interval(after: elapsed), case .intervals(let reps, _, _) = step.dose {
                screen.label = interval.on ? "On" : "Off"
                screen.big = Format.countdown(interval.left)
                screen.left = interval.left
                screen.detail = "Rep \(interval.rep) of \(reps) · " + screen.detail
                screen.rep = interval.rep
                screen.progress = Self.fraction(1 - interval.left / interval.length)
                screen.resting = !interval.on
            }
        }
        screen.recovery = recoveryBar(for: step, at: t)
        return screen
    }

    /// While a filler (or its side switch) runs, how long until the main exercise is ready again.
    func recoveryBar(for step: Step, at t: Date) -> RecoveryBar? {
        guard step.fills != nil, let left = workout.recoveryLeft(at: t), let main = mainStep,
            let length = main.recovery
        else { return nil }
        return RecoveryBar(
            label: "\(name(of: main.exerciseID)) ready in", left: Format.clock(left),
            fraction: Self.fraction(left / length))
    }

    /// The next different exercise. "In this rest" when it follows this set directly (a filler).
    func upcoming(after step: Step) -> Upcoming? {
        let later = workout.steps[(workout.index + 1)...]
        guard let next = later.first(where: { $0.exerciseID != step.exerciseID }) else { return nil }
        let direct = later.prefix { $0.exerciseID == step.exerciseID }.allSatisfy { $0.set == step.set }
        let inRest = direct && next.fills == step.exerciseID
        return Upcoming(label: inRest ? "In this rest" : "Then", name: name(of: next.exerciseID))
    }

    func name(of id: Exercise.ID) -> String { names[id] ?? id }

    /// The step whose rest is running: a side switch belongs to the side just done, else the main set's recovery.
    var restOwner: Step? {
        let previous = past.last
        return previous?.recovery != nil ? previous : mainStep
    }

    /// Steps before the current one.
    var past: ArraySlice<Step> { workout.steps[..<min(workout.index, workout.steps.count)] }

    /// The last main step before the current one; its recovery is the rest or filler window.
    var mainStep: Step? {
        past.last { $0.fills == nil }
    }

    /// Generic: sided work includes legs and hips, not only hands.
    public static func side(_ side: Side) -> String {
        switch side {
        case .left: "Left"
        case .right: "Right"
        case .both: "Both sides"
        }
    }

    nonisolated static func fraction(_ x: Double) -> Double { min(1, max(0, x)) }
}
