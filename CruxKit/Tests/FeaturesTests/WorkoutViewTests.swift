import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

/// Renders each phase once; layout itself is checked in the simulator.
@MainActor
struct WorkoutViewTests {
    let clock = Clock()

    func render(_ steps: [Step], after seconds: [Double]) -> CGImage? {
        let runner = WorkoutRunner(
            sessionID: UUID(), steps: steps, names: [:], logs: FakeLogs(), usage: FakeUsage(),
            now: { [clock] in clock.now })
        for s in seconds {
            clock.now = clock.now.addingTimeInterval(s)
            runner.tick()
        }
        let renderer = ImageRenderer(content: WorkoutView(runner: runner).frame(width: 390, height: 844))
        return renderer.cgImage
    }

    @Test func rendersEveryPhase() {
        let main = Step(
            exerciseID: "hang", set: 1, side: .left, dose: .time(.seconds(10)), load: .bodyweight,
            recovery: .seconds(120), fills: nil)
        let filler = Step(
            exerciseID: "hips", set: 1, side: .right, dose: .reps(8), load: .bodyweight, recovery: nil, fills: "hang")
        let next = Step(
            exerciseID: "hang", set: 2, side: .both, dose: .time(.seconds(10)), load: .bodyweight, recovery: nil,
            fills: nil)
        #expect(render([main, filler, next], after: []) != nil)
        #expect(render([main, filler, next], after: [10]) != nil)
        #expect(render([main, next], after: [10]) != nil)
        #expect(render([], after: []) != nil)
    }

    @Test func rendersTheTitleAsAHowToButton() {
        let runner = WorkoutRunner(
            sessionID: UUID(),
            steps: [
                Step(
                    exerciseID: "pull", set: 1, side: .both, dose: .reps(5), load: .bodyweight, recovery: nil,
                    fills: nil)
            ],
            names: [:], howTo: ["pull": HowTo(name: "Pull", cues: ["[link](https://x.test)"])], logs: FakeLogs(),
            usage: FakeUsage(), now: { [clock] in clock.now })
        let view = WorkoutView(runner: runner)
        #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
        runner.openHowTo()
        #expect(ImageRenderer(content: view.sheet(runner.shownHowTo!).frame(width: 390, height: 600)).cgImage != nil)
    }

    @Test func rendersTheRatingRowsAndChipsSelect() {
        let runner = WorkoutRunner(
            sessionID: UUID(), steps: [], names: [:], logs: FakeLogs(), usage: FakeUsage(),
            now: { [clock] in clock.now })
        let rating = SetRating(set: 1, rpe: RPE(8), pain: nil)
        #expect(ImageRenderer(content: RatingView(rating: rating, askingPain: false, runner: runner)).cgImage != nil)
        #expect(ImageRenderer(content: RatingView(rating: rating, askingPain: true, runner: runner)).cgImage != nil)
        var picked: [Int] = []
        ChoiceRow(options: ChoiceRow.numbers(5...6), selected: nil, tint: Palette.accent, columns: 2) {
            picked.append($0)
        }.action(6)()
        #expect(picked == [6])
    }

    @Test(arguments: [true, false])
    func rendersTheLiveActivity(_ running: Bool) {
        let now = Date(timeIntervalSince1970: 0)
        let state = LiveState(
            title: "Repeaters", label: "On", big: running ? "" : "8", detail: "Rep 1 of 6", from: now,
            ends: running ? now.addingTimeInterval(7) : nil, resting: !running)
        #expect(ImageRenderer(content: LiveActivityView(state: state)).cgImage != nil)
    }

    @Test func rendersThePostSessionScreen() {
        let runner = WorkoutRunner(
            sessionID: UUID(), steps: [], names: [:], logs: FakeLogs(), usage: FakeUsage(),
            now: { [clock] in clock.now })
        runner.tick()
        runner.amount(index: 2)
        #expect(runner.session?.volume == .more)
        #expect(ImageRenderer(content: WorkoutView(runner: runner).frame(width: 390, height: 844)).cgImage != nil)
    }

    @Test(arguments: [
        (WorkoutScreen.Primary.pause, "pause.fill", "Pause"), (.resume, "play.fill", "Resume"),
        (.done, "checkmark", "Done"), (.skip, "forward.end.fill", "Skip rest"),
    ])
    func primaryControlIcons(_ p: WorkoutScreen.Primary, _ symbol: String, _ label: String) {
        #expect(Controls.symbol(p) == symbol && Controls.label(p) == label)
    }

    @Test func restingTintsBlue() {
        var screen = WorkoutScreen(
            phase: .work, eyebrow: "", title: "", label: "", big: "", detail: "", side: .both, primary: .pause,
            progress: 0, resting: false)
        #expect(WorkoutView.tint(screen) == Palette.accent)
        screen.phase = .filler
        #expect(WorkoutView.tint(screen) == Palette.accent)
        screen.resting = true
        #expect(WorkoutView.tint(screen) == Palette.rest)
    }
}
