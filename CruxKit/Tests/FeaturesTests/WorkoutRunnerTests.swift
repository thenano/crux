import Domain
import Foundation
import Testing

@testable import Features

actor FakeLogs: SessionLogRepository {
    var saved: [SessionLog] = []
    func save(_ log: SessionLog) { saved.append(log) }
    func logs() -> [SessionLog] { saved }
    func deleteAll() { saved = [] }
}

actor FakeUsage: UsageCounter {
    var events: [UsageEvent] = []
    func record(_ event: UsageEvent) { events.append(event) }
    func counts() -> [UsageEvent: Int] { events.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
}

final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSinceReferenceDate: 0)
}

@MainActor
struct WorkoutRunnerTests {
    let clock = Clock()
    let logs = FakeLogs()
    let usage = FakeUsage()
    let id = UUID(uuidString: "00000000-0000-0000-0000-000000000009")!

    func step(
        _ id: String, set: Int = 1, side: Side = .both, dose: Dose = .time(.seconds(10)), load: Load = .bodyweight,
        recovery: Int? = nil, fills: String? = nil
    ) -> Step {
        Step(
            exerciseID: id, set: set, side: side, dose: dose, load: load, recovery: recovery.map { .seconds($0) },
            fills: fills)
    }

    func runner(_ steps: [Step]) -> WorkoutRunner {
        WorkoutRunner(
            sessionID: id, steps: steps, names: ["hang": "Max hang", "hips": "90/90 hip switch"], logs: logs,
            usage: usage, now: { [clock] in clock.now })
    }

    func advance(_ seconds: Double, _ r: WorkoutRunner) {
        clock.now = clock.now.addingTimeInterval(seconds)
        r.tick()
    }

    @Test func showsTheCurrentTimedStep() {
        let r = runner([
            step("hang", load: .edge(mm: 20, kg: 12), recovery: 60), step("hang", set: 2, load: .edge(mm: 20, kg: 12)),
        ])
        advance(4, r)
        let s = r.screen
        #expect(s.title == "Max hang" && s.eyebrow == "Set 1 of 2" && s.big == "6" && s.detail == "20 mm · +12 kg")
        #expect(s.primary == .pause && s.phase == .work && s.progress == 0.4)
    }

    @Test func restShowsTimeLeftAndWhatIsNext() {
        let r = runner([step("hang", recovery: 60), step("hang", set: 2)])
        advance(10, r)
        advance(5, r)
        #expect(r.screen.phase == .rest && r.screen.big == "0:55" && r.screen.eyebrow == "Up next · Set 2 of 2")
        #expect(r.screen.next == "Max hang" && r.screen.primary == .skip)
        r.primary()
        #expect(r.screen.phase == .work && r.screen.progress == 0)
    }

    @Test func longHoldsShowAClockAndUnknownNamesShowTheirID() {
        let r = runner([step("plank", dose: .time(.seconds(90)))])
        #expect(r.screen.big == "1:30" && r.screen.title == "plank")
    }

    @Test func fillerShowsRepsSideAndRecoveryBar() {
        let r = runner([
            step("hang", recovery: 120), step("hips", side: .left, dose: .reps(8), fills: "hang"),
            step("hang", set: 2),
        ])
        advance(10, r)
        advance(30, r)
        let s = r.screen
        #expect(s.big == "8" && s.side == .left && s.primary == .done && s.phase == .filler)
        #expect(s.recovery == RecoveryBar(label: "Max hang ready in", left: "1:30", fraction: 0.75))
    }

    @Test func controlsDriveTheWorkoutAndCountUsage() async {
        let r = runner([step("hang", recovery: 60), step("hang", set: 2, dose: .reps(5))])
        r.primary()
        #expect(r.screen.primary == .resume)
        r.primary()
        r.skip()
        r.skip()
        r.back()
        r.skip()
        r.skip()
        r.primary()
        #expect(r.screen.phase == .finished)
        await r.pending?.value
        #expect(
            await usage.events == [
                .workoutStarted, .workoutPause, .workoutResume, .workoutSkip, .workoutSkip, .workoutBack,
                .workoutSkip, .workoutSkip, .workoutDone, .workoutFinished,
            ])
    }

    @Test func finishingSavesTheSessionOnce() async {
        let r = runner([step("hang", dose: .reps(5))])
        r.primary()
        r.tick()
        await r.pending?.value
        let saved = await logs.saved
        #expect(saved.count == 1 && saved[0].sessionID == id && saved[0].sets.map(\.dose) == [.reps(5)])
        #expect(saved[0].date == clock.now)
    }

    @Test func amendingTheLastSetUpdatesTheLog() {
        let r = runner([step("hang"), step("hang", set: 2)])
        advance(10, r)
        r.rate(RPE(8))
        #expect(r.workout.logs[0].rpe == RPE(8))
        #expect(r.screen.next == nil)
    }

    @Test(arguments: [
        (Load.bodyweight, "Bodyweight"), (.addedKg(-5), "−5 kg"), (.weight(22.5), "22.5 kg"), (.band, "Band"),
        (.addedKg(5), "+5 kg"), (.edge(mm: 18, kg: 0), "18 mm"), (.edgeLift(mm: 20, kg: 30), "20 mm · lift 30 kg"),
    ])
    func loadsReadPlainly(_ load: Load, _ text: String) {
        #expect(WorkoutRunner.describe(load) == text)
    }

    @Test func runTicksUntilCancelled() async {
        let r = runner([step("hang")])
        clock.now = clock.now.addingTimeInterval(10)
        let task = Task { await r.run() }
        task.cancel()
        await task.value
        #expect(r.screen.phase == .finished)
    }

    @Test func clockFormat() {
        #expect(WorkoutRunner.clock(.seconds(125)) == "2:05" && WorkoutRunner.clock(.milliseconds(-300)) == "0:00")
        #expect(WorkoutRunner.clock(.milliseconds(59_100)) == "1:00")
    }
}
