import Foundation
import Testing

@testable import Domain

struct WorkoutTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 0)

    func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    func step(
        _ id: String, set: Int = 1, side: Side = .both, dose: Dose = .time(.seconds(10)), recovery: Int? = nil,
        fills: String? = nil
    ) -> Step {
        Step(
            exerciseID: id, set: set, side: side, dose: dose, load: .bodyweight,
            recovery: recovery.map { .seconds($0) }, fills: fills)
    }

    @Test func emptyWorkoutIsFinished() {
        #expect(Workout(steps: [], now: t0).state == .finished)
    }

    @Test func timedStepRunsOutThenRests() {
        var w = Workout(steps: [step("hang", recovery: 60), step("hang", set: 2)], now: t0)
        #expect(w.remaining(at: at(4)) == .seconds(6))
        w.tick(at(9))
        #expect(w.index == 0)
        w.tick(at(12))
        #expect(w.index == 1 && w.state == .resting(until: at(70)))
        #expect(w.remaining(at: at(40)) == .seconds(30))
        #expect(w.logs == [SetLog(exerciseID: "hang", load: .bodyweight, dose: .time(.seconds(10)))])
        w.tick(at(71))
        #expect(w.state == .working(started: at(70), banked: .zero))
    }

    @Test func repsWaitForDoneAndShowNoTimer() {
        var w = Workout(steps: [step("pull-up", dose: .reps(5))], now: t0)
        w.tick(at(500))
        #expect(w.index == 0 && w.remaining(at: at(500)) == nil)
        w.done(at(501))
        #expect(w.state == .finished && w.logs.map(\.dose) == [.reps(5)] && w.current == nil)
    }

    @Test func fillersRunInsideTheRecoveryThenWaitItOut() {
        var w = Workout(
            steps: [
                step("hang", recovery: 120), step("hips", dose: .reps(8), fills: "hang"), step("hang", set: 2),
            ], now: t0)
        w.tick(at(10))
        #expect(w.state == .working(started: at(10), banked: .zero) && w.current?.exerciseID == "hips")
        #expect(w.recoveryLeft(at: at(40)) == .seconds(90))
        w.done(at(50))
        #expect(w.state == .resting(until: at(130)))
        w.tick(at(130))
        #expect(w.current?.set == 2 && w.recoveryLeft(at: at(131)) == nil)
    }

    @Test func overrunningFillerStartsTheNextMainAtOnce() {
        var w = Workout(
            steps: [step("hang", recovery: 30), step("hips", dose: .reps(8), fills: "hang"), step("hang", set: 2)],
            now: t0)
        w.tick(at(10))
        w.done(at(100))
        #expect(w.state == .working(started: at(100), banked: .zero) && w.current?.set == 2)
    }

    @Test func pauseBanksElapsedTime() {
        var w = Workout(steps: [step("hang")], now: t0)
        w.pause(at(4))
        #expect(w.state == .paused(banked: .seconds(4)) && w.remaining(at: at(100)) == .seconds(6))
        w.tick(at(100))
        #expect(w.index == 0)
        w.resume(at(100))
        w.tick(at(106))
        #expect(w.state == .finished)
    }

    @Test func pauseAndResumeOnlyApplyToTimedWork() {
        var w = Workout(steps: [step("pull-up", dose: .reps(5))], now: t0)
        w.pause(at(1))
        w.resume(at(2))
        #expect(w.state == .working(started: t0, banked: .zero))
    }

    @Test func doneEndsTimedWorkEarlyAndLogsWhatWasDone() {
        var w = Workout(steps: [step("hang")], now: t0)
        w.done(at(7))
        #expect(w.logs.map(\.dose) == [.time(.seconds(7))])
    }

    @Test func skipLogsSkippedAndSkipsRest() {
        var w = Workout(steps: [step("hang", recovery: 60), step("hang", set: 2)], now: t0)
        w.skip(at(2))
        #expect(w.logs.map(\.skipped) == [true] && w.state == .resting(until: at(62)))
        w.skip(at(3))
        #expect(w.state == .working(started: at(3), banked: .zero) && w.logs.count == 1)
    }

    @Test func backRedoesThePreviousStep() {
        var w = Workout(steps: [step("hang", recovery: 60), step("hang", set: 2)], now: t0)
        w.tick(at(10))
        w.back(at(20))
        #expect(w.index == 0 && w.logs.isEmpty && w.state == .working(started: at(20), banked: .zero))
        w.back(at(25))
        #expect(w.index == 0 && w.state == .working(started: at(25), banked: .zero))
    }

    @Test func sidesFollowEachOtherWithoutRest() {
        var w = Workout(steps: [step("lift", side: .left), step("lift", side: .right, recovery: 60)], now: t0)
        w.tick(at(10))
        #expect(w.current?.side == .right && w.state == .working(started: at(10), banked: .zero))
        w.tick(at(20))
        #expect(w.logs.map(\.side) == [.left, .right] && w.state == .finished)
    }

    @Test func aContextSwitchKeepsWhatIsDoneAndSwapsTheRest() {
        var w = Workout(steps: [step("pull"), step("pull", set: 2, recovery: 60), step("hang")], now: t0)
        w.done(at(10))
        let rows = [step("pull", set: 2, recovery: 60), step("rows"), step("pull")]
        w.replaceRemaining(with: rows, at: at(20))
        #expect(w.steps.map(\.exerciseID) == ["pull", "pull", "rows"] && w.logs.count == 1)
        #expect(w.state == .working(started: at(20), banked: .zero))
        w.done(at(40))
        #expect(w.state == .resting(until: at(100)))
        w.replaceRemaining(with: [step("pull", set: 2), step("hang")], at: at(50))
        #expect(w.state == .resting(until: at(100)) && w.current?.exerciseID == "hang")
        w.replaceRemaining(with: [step("pull"), step("pull", set: 2)], at: at(60))
        #expect(w.state == .finished && w.recoveryUntil == nil)
    }

    @Test func cueTonesRiseToStartAndFallToStop() {
        #expect(Cue.go.tone.hertz > Cue.count(1).tone.hertz && Cue.count(2).tone.hertz > Cue.stop.tone.hertz)
        #expect(Cue.stop.tone.seconds > Cue.go.tone.seconds && Cue.go.tone.seconds > Cue.count(3).tone.seconds)
    }

    @Test func amendingASetReachesBothSidesPastItsFillers() {
        var w = Workout(
            steps: [
                step("lift", side: .left), step("lift", side: .right, recovery: 120),
                step("hips", dose: .reps(8), fills: "lift"), step("lift", set: 2, side: .left),
            ], now: t0)
        w.amend(set: 1, of: "lift") { $0.rpe = RPE(9) }
        #expect(w.logs.isEmpty)
        w.tick(at(10))
        w.tick(at(20))
        w.done(at(30))
        w.amend(set: 1, of: "lift") {
            $0.rpe = RPE(8)
            $0.pain = Pain(2)
        }
        #expect(w.logs.map(\.rpe) == [RPE(8), RPE(8), nil] && w.logs[1].pain == Pain(2))
        #expect(w.log(set: 1, of: "lift")?.rpe == RPE(8) && w.log(set: 2, of: "lift") == nil)
    }

    @Test func finishedIgnoresInput() {
        var w = Workout(steps: [], now: t0)
        w.tick(at(1))
        w.done(at(1))
        w.skip(at(1))
        w.pause(at(1))
        #expect(w.state == .finished && w.remaining(at: at(1)) == nil && w.logs.isEmpty)
    }
}
