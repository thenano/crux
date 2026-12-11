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

    @Test(arguments: [
        (WorkoutScreen.Primary.pause, "pause.fill", "Pause"), (.resume, "play.fill", "Resume"),
        (.done, "checkmark", "Done"), (.skip, "forward.end.fill", "Skip rest"),
    ])
    func primaryControlIcons(_ p: WorkoutScreen.Primary, _ symbol: String, _ label: String) {
        #expect(Controls.symbol(p) == symbol && Controls.label(p) == label)
    }

    @Test func phasesTint() {
        #expect(WorkoutView.tint(.work) == Palette.accent && WorkoutView.tint(.rest) == Palette.rest)
    }
}
