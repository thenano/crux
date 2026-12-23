import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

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

    @Test func theTitleOpensHowToForTheExerciseOnScreen() async {
        let pull = HowTo(name: "Pull", cues: ["Brace"])
        let hang = HowTo(name: "Hang", video: URL(string: "https://example.com/hang"))
        let r = WorkoutRunner(
            sessionID: id,
            steps: [step("pull", dose: .reps(5), recovery: 60), step("hang"), step("row", dose: .reps(5))],
            names: [:], howTo: ["pull": pull, "hang": hang, "row": HowTo(name: "Row")],
            logs: logs, usage: usage, now: { [clock] in clock.now })
        #expect(r.screen.howTo == pull)
        r.primary()
        #expect(r.screen.phase == .rest && r.screen.howTo == hang)
        r.primary()
        #expect(r.screen.phase == .work && r.screen.howTo == hang)
        r.openHowTo()
        #expect(r.shownHowTo == hang)
        r.shownHowTo = nil
        advance(10, r)
        #expect(r.screen.title == "row" && r.screen.howTo == nil)
        r.openHowTo()
        #expect(r.shownHowTo == nil)
        await r.pending?.value
        #expect(await usage.events.filter { $0 == .cuesOpened }.count == 1)
    }

    @Test func showsTheCurrentTimedStep() {
        let r = runner([
            step("hang", load: .edge(mm: 20, kg: 12), recovery: 60), step("hang", set: 2, load: .edge(mm: 20, kg: 12)),
        ])
        advance(4, r)
        let s = r.screen
        #expect(s.title == "Max hang" && s.eyebrow == "Set 1 of 2" && s.big == "6" && s.detail == "20 mm · +12 kg")
        #expect(s.label == "Go" && s.primary == .pause && s.phase == .work && s.progress == 0.4 && !s.resting)
    }

    @Test func restKeepsTheTitleAndShowsRestInTheDial() {
        let r = runner([step("hang", recovery: 60), step("hang", set: 2)])
        advance(10, r)
        advance(5, r)
        let s = r.screen
        #expect(s.phase == .rest && s.title == "Max hang" && s.eyebrow == "Set 2 of 2" && s.label == "Rest")
        #expect(s.big == "55" && s.detail == "Bodyweight" && s.primary == .skip && s.resting)
        r.primary()
        #expect(r.screen.phase == .work && r.screen.progress == 0)
    }

    @Test func intervalsCountHoldsAndPauses() {
        let r = runner([
            step("hang", dose: .intervals(reps: 6, on: .seconds(7), off: .seconds(3)), load: .edge(mm: 20, kg: 0))
        ])
        advance(8, r)
        var s = r.screen
        #expect(s.label == "Off" && s.big == "2" && s.detail == "Rep 1 of 6 · 20 mm" && s.resting)
        #expect(abs(s.progress - 1.0 / 3) < 0.001 && s.primary == .pause)
        advance(2, r)
        s = r.screen
        #expect(s.label == "On" && s.big == "7" && s.detail == "Rep 2 of 6 · 20 mm" && !s.resting)
    }

    @Test func sidesSwitchWithAShortRest() {
        let r = runner([step("lift", side: .left, recovery: 10), step("lift", side: .right, recovery: 60)])
        #expect(r.screen.side == .left && r.screen.next == nil)
        advance(10, r)
        advance(3, r)
        let s = r.screen
        #expect(s.phase == .rest && s.label == "Switch" && s.detail == "Right" && s.big == "7" && s.side == .right)
    }

    @Test func nextIsTheNextDifferentExercise() {
        let r = runner([
            step("hang", recovery: 120), step("hips", side: .left, dose: .reps(8), fills: "hang"),
            step("hang", set: 2), step("pull-up", dose: .reps(5)),
        ])
        #expect(r.screen.next == Upcoming(label: "In this rest", name: "90/90 hip switch"))
        advance(10, r)
        #expect(r.screen.next == Upcoming(label: "Then", name: "Max hang"))
        r.primary()
        r.skip()
        #expect(r.screen.title == "Max hang" && r.screen.next == Upcoming(label: "Then", name: "pull-up"))
    }

    @Test func aFillerAfterBothSidesRunsInThisRest() {
        let r = runner([
            step("hang", side: .left, recovery: 10), step("hang", side: .right, recovery: 120),
            step("hips", dose: .reps(8), fills: "hang"),
        ])
        #expect(r.screen.next == Upcoming(label: "In this rest", name: "90/90 hip switch"))
        #expect(
            WorkoutRunner.side(.left) == "Left" && WorkoutRunner.side(.right) == "Right"
                && WorkoutRunner.side(.both) == "Both sides")
    }

    @Test func fillerShowsRepsSideAndRecoveryBar() {
        let r = runner([
            step("hang", recovery: 120), step("hips", side: .left, dose: .reps(8), fills: "hang"),
            step("hang", set: 2),
        ])
        advance(10, r)
        advance(30, r)
        let s = r.screen
        #expect(s.big == "8" && s.label == "Reps" && s.side == .left && s.primary == .done && s.phase == .filler)
        #expect(s.recovery == RecoveryBar(label: "Max hang ready in", left: "1:30", fraction: 0.75))
    }

    @Test func aSidedFillerSwitchesWithAShortRest() {
        let r = runner([
            step("hang", recovery: 120), step("bridge", side: .left, recovery: 10, fills: "hang"),
            step("bridge", side: .right, fills: "hang"), step("hang", set: 2),
        ])
        advance(10, r)
        advance(10, r)
        let s = r.screen(at: clock.now.addingTimeInterval(2.5))
        #expect(s.label == "Switch" && s.detail == "Right" && s.title == "bridge" && s.progress == 0.25)
        #expect(s.rating == nil && s.phase == .rest)
        #expect(s.recovery?.label == "Max hang ready in")
    }

    @Test func longHoldsShowAClockAndUnknownNamesShowTheirID() {
        let r = runner([step("plank", dose: .time(.seconds(90)))])
        #expect(r.screen.big == "1:30" && r.screen.title == "plank")
    }

    @Test func screenIsContinuousBetweenTicks() {
        let r = runner([step("hang")])
        #expect(r.screen(at: clock.now.addingTimeInterval(2.5)).progress == 0.25)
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
        #expect(saved[0].date == clock.now && saved[0].place == nil && saved[0].minutes == 0)
    }

    @Test func postSessionAnswersUpdateTheSavedSession() async {
        let r = runner([step("hang"), step("hang", set: 2)])
        r.feel(4)
        r.save()
        #expect(r.summary == nil && !r.closed)
        advance(10, r)
        r.skip()
        clock.now = clock.now.addingTimeInterval(110)
        #expect(r.summary?.minutes == 0 && r.summary?.sets == 1)
        r.feel(4)
        r.amount(.more)
        r.save()
        await wait { !r.closed }
        await r.pending?.value
        let saved = await logs.saved
        #expect(saved.count == 1 && saved[0].enjoyment == 4 && saved[0].volume == .more && saved[0].unfinished == nil)
        #expect(await usage.events.suffix(3) == [.sessionFeel, .sessionAmount, .sessionSaved])
    }

    @Test func theRestCorrectsTheLoadForThisAndLaterSets() async {
        let r = runner([
            step("hang", load: .weight(16), recovery: 30), step("hang", set: 2, load: .weight(16), recovery: 30),
            step("hang", set: 3, load: .weight(16)),
        ])
        r.heavier()
        #expect(r.workout.logs.isEmpty)
        advance(10, r)
        #expect(r.screen.rating?.load == .weight(16))
        r.heavier()
        r.heavier()
        r.lighter()
        #expect(
            r.workout.logs[0].load == .weight(17)
                && r.workout.steps.map(\.load) == [.weight(16), .weight(17), .weight(17)])
        let view = RatingView(rating: r.screen.rating!, askingPain: false, runner: r)
        #expect(ImageRenderer(content: view.frame(width: 390)).cgImage != nil)
        await r.pending?.value
        #expect(await usage.events.filter { $0 == .loadCorrected }.count == 3)
        let bare = runner([step("hang", recovery: 30), step("hang", set: 2)])
        advance(10, bare)
        bare.heavier()
        #expect(bare.screen.rating?.load == nil && bare.workout.logs[0].load == .bodyweight)
    }

    @Test func theRestAsksAboutTheSetJustDone() async {
        let r = runner([
            step("hang", side: .left, recovery: 10), step("hang", side: .right, recovery: 60), step("hang", set: 2),
        ])
        r.rate(RPE(7))
        #expect(r.screen.rating == nil && r.workout.logs.isEmpty)
        advance(10, r)
        #expect(r.screen.label == "Switch" && r.screen.rating == nil)
        advance(10, r)
        advance(10, r)
        #expect(r.screen.rating == SetRating(name: "Max hang", set: 1, rpe: nil, pain: nil))
        r.rate(level: 8)
        r.togglePain()
        #expect(r.askingPain)
        r.reportPain(level: 4)
        #expect(!r.askingPain)
        #expect(r.screen.rating == SetRating(name: "Max hang", set: 1, rpe: RPE(8), pain: Pain(4)))
        #expect(r.workout.logs.map(\.rpe) == [RPE(8), RPE(8)])
        await r.pending?.value
        #expect(await usage.events.suffix(3) == [.setRated, .painToggled, .painReported])
    }

    @Test func aSetOnAnInjuredAreaAsksAboutPainFirst() async {
        let hips = Step(
            exerciseID: "hips", set: 1, side: .both, dose: .reps(5), load: .bodyweight, recovery: .seconds(60),
            fills: nil, rated: false)
        let r = WorkoutRunner(
            sessionID: id, steps: [hips, step("hang", recovery: 60), step("hang", set: 2)], names: [:], logs: logs,
            usage: usage, now: { [clock] in clock.now }, rehab: ["hips"])
        #expect(!r.askingPain)
        r.primary()
        #expect(r.askingPain && r.rating?.name == "hips")
        r.togglePain()
        #expect(!r.askingPain)
        r.togglePain()
        r.reportPain(level: 0)
        #expect(!r.askingPain && r.workout.logs[0].pain == Pain(0))
        r.skip()
        advance(10, r)
        #expect(r.rating?.name == "hang" && !r.askingPain)
    }

    @Test func aRestRatesItsMainSetThenWhatRanInIt() async {
        let mobility = Step(
            exerciseID: "hips", set: 1, side: .both, dose: .reps(5), load: .bodyweight, recovery: nil, fills: "hang",
            rated: false)
        let r = runner([
            step("hang", recovery: 120), step("press", dose: .reps(5), load: .weight(20), fills: "hang"), mobility,
            step("hang", set: 2),
        ])
        advance(10, r)
        r.primary()
        r.primary()
        #expect(r.screen.ratings == ["Max hang", "press"] && r.screen.rating?.name == "Max hang")
        r.rate(level: 9)
        #expect(r.screen.rating?.name == "press" && r.screen.rating?.load == .weight(20))
        r.rate(level: 7)
        #expect(r.workout.logs.map(\.rpe) == [RPE(9), RPE(7), nil])
        r.pick(rating: 0)
        #expect(r.screen.rating?.name == "Max hang" && r.screen.rating?.rpe == RPE(9))
        let card = RatingView(rating: r.rating!, names: r.ratingNames, askingPain: false, runner: r)
        #expect(ImageRenderer(content: card.frame(width: 390)).cgImage != nil)
        r.skip()
        advance(10, r)
        #expect(r.rating == SetRating(name: "Max hang", set: 2, rpe: nil, pain: nil) && r.session != nil)
        r.rate(level: 10)
        await r.pending?.value
        let saved = await logs.saved
        #expect(saved.count == 1 && saved[0].sets.last?.rpe == RPE(10))
    }

    @Test func everySetIsSavedAsItIsDone() async {
        let r = runner([step("hang", recovery: 60), step("hang", set: 2)])
        advance(10, r)
        await r.pending?.value
        var saved = await logs.saved
        #expect(saved.count == 1 && saved[0].sets.count == 1 && saved[0].unfinished == true)
        r.close()
        #expect(r.askingToEnd && !r.closed)
        r.end()
        await r.pending?.value
        saved = await logs.saved
        #expect(saved.count == 1 && saved[0].unfinished == nil && r.session != nil && !r.askingToEnd)
        r.close()
        #expect(r.closed)
        #expect(await usage.events.contains(.workoutEnded))
        let fresh = runner([step("hang")])
        fresh.close()
        #expect(fresh.closed && !fresh.askingToEnd)
    }

    @Test func aFailedSaveKeepsTheLastScreenUp() async {
        let r = WorkoutRunner(
            sessionID: id, steps: [step("hang", dose: .reps(5))], names: [:], logs: BrokenLogs(), usage: usage,
            now: { [clock] in clock.now })
        r.primary()
        r.save()
        await wait { !r.unsaved }
        #expect(!r.closed)
        let view = WorkoutView(runner: r)
        #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
    }

    @Test func timeOutOfTheAppIsNotTrained() {
        let r = runner([step("hang", recovery: 30), step("hang", set: 2), step("hang", set: 3)])
        r.leave()
        clock.now = clock.now.addingTimeInterval(600)
        r.comeBack()
        #expect(r.workout.logs.count == 1 && r.screen.primary == .resume)
        r.primary()
        advance(10, r)
        #expect(r.workout.logs.count == 2)
    }

    @Test func skippedSetsAreNotRated() {
        let r = runner([step("hang", recovery: 60), step("hang", set: 2)])
        r.skip()
        #expect(r.screen.phase == .rest && r.screen.rating == nil)
    }

    @Test(arguments: [
        (Load.bodyweight, "Bodyweight"), (.addedKg(-5), "−5 kg"), (.weight(22.5), "22.5 kg"), (.band, "Band"),
        (.addedKg(5), "+5 kg"), (.edge(mm: 18, kg: 0), "18 mm"), (.edgeLift(mm: 20, kg: 30), "20 mm · lift 30 kg"),
    ])
    func loadsReadPlainly(_ load: Load, _ text: String) {
        #expect(Format.describe(load) == text)
    }

    @Test func runTicksUntilCancelled() async {
        let r = runner([step("hang")])
        clock.now = clock.now.addingTimeInterval(10)
        let task = Task { await r.run() }
        task.cancel()
        await task.value
        #expect(r.screen.phase == .finished)
    }

    @Test func cuesMarkStartsRestsAndTheLastSecondsOfARest() {
        let cues = Cues()
        let r = WorkoutRunner(
            sessionID: id,
            steps: [
                step("hang", dose: .intervals(reps: 2, on: .seconds(7), off: .seconds(3)), recovery: 5),
                step("hang", set: 2),
            ],
            names: [:], logs: logs, usage: usage, now: { [clock] in clock.now }, cues: cues)
        for _ in 0..<26 { advance(1, r) }
        // Rep 1 on, its 3 s off is all countdown; rep 2 on, set rest (stop, then the last 3 s); set 2.
        #expect(
            cues.played == [.go, .count(3), .count(2), .count(1), .go, .stop, .count(3), .count(2), .count(1), .go])
        let finished = runner([])
        finished.tick()
        #expect(finished.cueKey == "")
    }

    @Test func correctingTheLoadInARestPlaysNoTone() {
        let cues = Cues()
        let r = WorkoutRunner(
            sessionID: id,
            steps: [step("hang", load: .weight(16), recovery: 30), step("hang", set: 2, load: .weight(16))],
            names: [:], logs: logs, usage: usage, now: { [clock] in clock.now }, cues: cues)
        r.tick()
        advance(10, r)
        #expect(cues.played == [.go, .stop])
        r.heavier()
        advance(1, r)
        r.lighter()
        advance(1, r)
        #expect(cues.played == [.go, .stop])
    }

    @Test func getReadyCountsInWithoutAStopTone() {
        let cues = Cues()
        let r = WorkoutRunner(
            sessionID: id, steps: [step("hang")], names: ["hang": "Max hang"], logs: logs, usage: usage,
            now: { [clock] in clock.now }, cues: cues, leadIn: .seconds(5))
        let s = r.screen
        #expect(s.label == "Get ready" && s.big == "5" && s.title == "Max hang" && s.eyebrow == "Set 1 of 1")
        #expect(s.phase == .rest && s.primary == .skip && s.resting && s.rating == nil && s.left == .seconds(5))
        #expect(r.screen(at: clock.now.addingTimeInterval(2.5)).progress == 0.5)
        for _ in 0..<6 { advance(1, r) }
        #expect(cues.played == [.count(3), .count(2), .count(1), .go] && r.screen.label == "Go")
    }

    @Test func theLockScreenUpdatesOnlyWhenThePhaseOrTimerChanges() {
        let live = Live()
        let r = WorkoutRunner(
            sessionID: id, steps: [step("hang", recovery: 5), step("pull", dose: .reps(5))], names: ["hang": "Hang"],
            logs: logs, usage: usage, now: { [clock] in clock.now }, live: live)
        r.tick()
        advance(1, r)
        #expect(live.shown.count == 1)
        let first = live.shown[0]
        #expect(first?.title == "Hang" && first?.label == "Go" && first?.big == "")
        #expect(first?.ends == first?.from.addingTimeInterval(10))
        r.primary()
        r.tick()
        #expect(live.shown.last??.ends == nil && live.shown.last??.big == "9")
        r.primary()
        advance(9, r)
        #expect(live.shown.last??.label == "Rest" && live.shown.last??.resting == true)
        advance(5, r)
        #expect(live.shown.last??.big == "5" && live.shown.last??.ends == nil)
        r.primary()
        #expect(live.shown.last! == nil)
        r.tick()
        #expect(r.liveState(at: clock.now) == nil)
        r.endLive()
        #expect(live.shown.count == 6 && r.liveKey == "")
    }

    @Test func clockFormat() {
        #expect(Format.clock(.seconds(125)) == "2:05" && Format.clock(.milliseconds(-300)) == "0:00")
        #expect(Format.clock(.milliseconds(59_100)) == "1:00")
    }
}
