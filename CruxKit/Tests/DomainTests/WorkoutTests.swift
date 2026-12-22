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

    @Test func aLeadInCountsDownBeforeTheFirstStep() {
        var w = Workout(steps: [step("hang")], now: t0, leadIn: .seconds(5))
        #expect(w.state == .ready(until: at(5)) && w.remaining(at: at(2)) == .seconds(3) && w.elapsed(at: at(2)) == nil)
        w.pause(at(1))
        w.done(at(1))
        w.tick(at(4))
        #expect(w.state == .ready(until: at(5)))
        w.tick(at(6))
        #expect(w.state == .working(started: at(5), banked: .zero) && w.logs.isEmpty)
        var early = Workout(steps: [step("hang")], now: t0, leadIn: .seconds(5))
        early.skip(at(1))
        #expect(early.state == .working(started: at(1), banked: .zero) && early.logs.isEmpty)
        #expect(Workout(steps: [], now: t0, leadIn: .seconds(5)).state == .finished)
    }

    @Test func aSidedFillerSwitchRestKeepsTheMainRecovery() {
        var w = Workout(
            steps: [
                step("hang", recovery: 120), step("bridge", side: .left, recovery: 10, fills: "hang"),
                step("bridge", side: .right, fills: "hang"), step("hang", set: 2),
            ], now: t0)
        w.tick(at(10))
        w.tick(at(20))
        #expect(w.state == .resting(until: at(30)) && w.recoveryUntil == at(130) && w.current?.side == .right)
        var skipped = w
        skipped.skip(at(22))
        #expect(skipped.state == .working(started: at(22), banked: .zero) && skipped.recoveryUntil == at(130))
        w.tick(at(30))
        #expect(w.state == .working(started: at(30), banked: .zero) && w.recoveryUntil == at(130))
        w.tick(at(40))
        #expect(w.state == .resting(until: at(130)))
        w.back(at(45))
        #expect(w.current?.side == .right && w.recoveryUntil == at(130))
        w.tick(at(55))
        #expect(w.state == .resting(until: at(130)))
    }

    @Test func timedStepRunsOutThenRests() {
        var w = Workout(steps: [step("hang", recovery: 60), step("hang", set: 2)], now: t0)
        #expect(w.remaining(at: at(4)) == .seconds(6))
        w.tick(at(9))
        #expect(w.index == 0)
        w.tick(at(12))
        #expect(w.index == 1 && w.state == .resting(until: at(70)))
        #expect(w.remaining(at: at(40)) == .seconds(30))
        #expect(
            w.logs == [
                SetLog(exerciseID: "hang", load: .bodyweight, dose: .time(.seconds(10)), target: .time(.seconds(10)))
            ])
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

    @Test func timeAwayEndsAtMostTheHoldAndRestThatWereRunning() {
        let steps = [step("a", recovery: 30), step("a", set: 2, recovery: 30), step("a", set: 3)]
        var w = Workout(steps: steps, now: t0)
        w.catchUp(at(5))
        #expect(w.state == .working(started: t0, banked: .zero))
        w.catchUp(at(600))
        #expect(w.index == 1 && w.state == .paused(banked: .zero) && w.logs.count == 1)
        w.catchUp(at(700))
        #expect(w.state == .paused(banked: .zero))
        var reps = Workout(steps: [step("a", recovery: 30), step("b", dose: .reps(5))], now: t0)
        reps.catchUp(at(600))
        #expect(reps.state == .working(started: at(600), banked: .zero))
        var resting = Workout(steps: steps, now: t0)
        resting.catchUp(at(12))
        #expect(resting.state == .resting(until: at(40)))
    }

    @Test func endingEarlyDropsTheStepsNotReached() {
        var w = Workout(steps: [step("a", recovery: 30), step("b")], now: t0)
        w.tick(at(10))
        w.end()
        #expect(w.state == .finished && w.steps.count == 1 && w.logs.count == 1 && w.recoveryUntil == nil)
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
