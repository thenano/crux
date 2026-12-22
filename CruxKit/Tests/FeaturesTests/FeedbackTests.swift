import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

@MainActor
struct FeedbackTests {
    let usage = FakeUsage()
    let context = PlanContext(
        slots: [.init(id: "hang", name: "Max hangs", alternatives: [("repeaters", "Repeaters")])],
        minuteChoices: [60, 90], minutes: 60, days: [.tuesday], order: [.strength, .climbing], place: "Gym",
        equipment: ["dumbbell"], week: ["Tue: Max hangs, 60 min"])

    func render(_ flow: FeedbackFlow) -> Bool {
        ImageRenderer(content: FeedbackView(flow: flow, done: {}).frame(width: 390, height: 900)).cgImage != nil
    }

    struct Advisor: PlanAdvisor {
        let isAvailable: Bool
        let reply: PlanAdvice?

        func advise(_ feedback: String, context: PlanContext) async throws -> PlanAdvice {
            guard let reply else { throw PlanAdvice.Failure.unreadable }
            return reply
        }
    }

    static let swap = PlanAdvice(edits: [.swap(slot: "hang", to: "repeaters")], rejected: 0, unsupported: [])

    @Test func withoutAPhoneModelOrKeyTheClaudeAppReadsIt() async {
        var applied: [[PlanEdit]] = []
        var previewed: [Set<Int>] = []
        let flow = FeedbackFlow(
            context: { _ in context }, apply: { applied.append($0) },
            preview: { edits, picked in
                previewed.append(picked)
                return [DayChange(title: "Tuesday", before: 60, after: 45, lines: [.init(edit: 0, text: "x")])]
            }, usage: usage, local: Advisor(isAvailable: false, reply: Self.swap))
        #expect(render(flow) && !flow.canAsk && !flow.readsHere)
        await flow.ask()
        #expect(flow.stage == .write)
        flow.text = "Tuesday is too long"
        #expect(render(flow))
        run({ applied.append([]) })()
        await wait { applied.isEmpty }
        applied = []
        await flow.ask()
        guard case .copy(let prompt) = flow.stage else { Issue.record("no prompt"); return }
        #expect(prompt.contains("Tuesday is too long") && render(flow))
        await flow.copied()
        #expect(flow.stage == .paste && render(flow))
        flow.paste([
            "{\"edits\": [{\"op\": \"minutes\", \"minutes\": 90}, {\"op\": \"minutes\", \"minutes\": 5},",
            "{\"op\": \"remove\", \"slot\": \"hang\", \"on\": [2]}],",
            "\"unsupported\": [\"weekends at the crag\"]}",
        ])
        guard case .review(let advice, .claude) = flow.stage else { Issue.record("no review"); return }
        #expect(advice.rejected == 1 && flow.edits.count == 2 && flow.picked == [0, 1] && render(flow))
        await flow.toggle(0)
        #expect(flow.picked == [1] && flow.changes.count == 1 && previewed.last == [1] && render(flow))
        await flow.toggle(0)
        await flow.toggle(1)
        await flow.approve()
        #expect(applied == [[.minutes(90)]] && flow.stage == .applied && render(flow))
        await flow.approve()
        #expect(applied.count == 1)
        #expect(await usage.events.filter { $0 == .feedbackChangeToggled }.count == 3)
    }

    @Test func unusableRepliesCanStartAgain() async {
        let flow = FeedbackFlow(context: { _ in context }, apply: { _ in }, usage: usage)
        flow.paste(["nothing useful"])
        #expect(flow.stage == .failed("That reply couldn't be used. Copy the whole reply and paste it again."))
        #expect(render(flow))
        flow.paste([String(repeating: "x", count: 20_001)])
        #expect(flow.stage == .failed("That reply is too long. Copy only Claude's reply."))
        flow.paste(["{\"edits\": [{\"op\": \"remove\", \"slot\": \"x\"}, {\"op\": \"remove\", \"slot\": \"y\"}]}"])
        #expect(flow.edits.isEmpty && flow.picked.isEmpty && render(flow))
        await flow.discard()
        let events = await usage.events
        #expect(flow.stage == .write && events == [.feedbackDiscarded])
        let one = PlanAdvice.decodeForTests("{\"edits\": [{\"op\": \"remove\", \"slot\": \"hang\"}]}", context)
        flow.paste(["{\"edits\": [{\"op\": \"remove\", \"slot\": \"hang\"}]}"])
        #expect(flow.stage == .review(one, .claude) && render(flow))
    }

    @Test func thePhoneReadsItFirstAndClaudeCanBeAskedAfter() async {
        let model = FeedbackFlow(
            context: { _ in context }, apply: { _ in }, usage: usage,
            local: Advisor(isAvailable: true, reply: Self.swap))
        model.text = "hangs feel stale"
        #expect(model.readsHere && render(model))
        await model.ask()
        #expect(model.stage == .review(Self.swap, .phone) && render(model))
        await model.askClaude()
        guard case .copy = model.stage else { Issue.record("no handoff"); return }
        let nothing = FeedbackFlow(
            context: { _ in context }, apply: { _ in }, usage: usage, local: Advisor(isAvailable: true, reply: nil))
        nothing.text = "hangs feel stale"
        await nothing.ask()
        #expect(nothing.stage == .review(PlanAdvice(edits: [], rejected: 0, unsupported: []), .phone))
        #expect(render(nothing))
        let events = await usage.events
        #expect(events.contains(.feedbackOnDevice) && events.contains(.feedbackAsked))
    }

    @Test func wordsAboutSessionsButNoExerciseGoToClaude() async {
        let swap = Self.swap
        let flow = FeedbackFlow(
            context: { _ in context }, apply: { _ in }, usage: usage, local: Advisor(isAvailable: true, reply: swap),
            claude: Advisor(isAvailable: true, reply: swap))
        flow.text = "crag warm-ups are too long"
        #expect(!flow.readsHere && render(flow))
        await flow.ask()
        #expect(flow.stage == .review(swap, .claude))
        flow.text = "no max hangs on crag days"
        #expect(flow.readsHere)
    }

    @Test func withAKeyClaudeAnswersInTheApp() async {
        let flow = FeedbackFlow(
            context: { _ in context }, apply: { _ in }, usage: usage,
            claude: Advisor(isAvailable: true, reply: Self.swap))
        await flow.askClaude()
        #expect(flow.stage == .write)
        flow.text = "hangs feel stale"
        await flow.ask()
        #expect(flow.stage == .review(Self.swap, .claude) && render(flow))
        let broken = FeedbackFlow(
            context: { _ in context }, apply: { _ in }, usage: usage, claude: Advisor(isAvailable: true, reply: nil))
        broken.text = "x"
        await broken.ask()
        #expect(broken.stage == .failed("Claude couldn't answer. Try again."))
    }

    @Test func thinkingShowsWhileAModelReads() async {
        struct Slow: PlanAdvisor {
            let isAvailable = true
            func advise(_ feedback: String, context: PlanContext) async throws -> PlanAdvice {
                try await Task.sleep(for: .seconds(5))
                throw CancellationError()
            }
        }
        for (local, claude, source) in [
            (Slow() as (any PlanAdvisor)?, nil as (any PlanAdvisor)?, FeedbackFlow.Source.phone),
            (nil, Slow(), .claude),
        ] {
            let flow = FeedbackFlow(
                context: { _ in context }, apply: { _ in }, usage: usage, local: local, claude: claude)
            flow.text = "hangs feel stale"
            let task = Task { await flow.ask() }
            await wait { flow.stage != .thinking(source) }
            #expect(flow.stage == .thinking(source) && render(flow))
            task.cancel()
            await task.value
        }
    }

    @Test func describesEachEditInPlainWords() {
        let d = { FeedbackFlow.describe($0, in: context) }
        #expect(d(.remove(slot: "hang")) == "Remove Max hangs" && d(.remove(slot: "x")) == "Remove x")
        #expect(d(.swap(slot: "hang", to: "repeaters")) == "Swap Max hangs for Repeaters")
        #expect(d(.swap(slot: "hang", to: "y")) == "Swap Max hangs for y")
        #expect(d(.minutes(90)) == "Sessions 1 h 30" && d(.days([.saturday, .tuesday])) == "Train Tue, Sat")
        #expect(d(.order([.climbing, .strength])) == "Climbing first" && d(.order([.strength])) == "Strength first")
        #expect(d(.lacks("dumbbell")) == "No dumbbell at Gym" && d(.place(.saturday, "Crag")) == "Saturdays at Crag")
        #expect(d(.removeOn(slot: "hang", [.saturday])) == "Remove Max hangs")
        #expect(d(.removeAs(slot: "hang", "x", [.saturday])) == "Remove x")
        #expect(d(.swapOn(slot: "hang", to: "repeaters", [.saturday])) == "Swap Max hangs for Repeaters")
    }

    @Test func painExercisesGoOnlyWhenIncludedThisTime() async {
        var asked: [Bool] = []
        let flow = FeedbackFlow(
            health: true,
            context: {
                asked.append($0); return context
            }, apply: { _ in }, usage: usage)
        flow.text = "less knee work"
        #expect(!flow.includeHealth && render(flow))
        await flow.ask()
        flow.paste(["{\"edits\": []}"])
        #expect(asked == [false, false])
        await flow.discard()
        flow.include(health: true)
        await wait { await !usage.events.contains(.healthIncluded) }
        #expect(render(flow))
        await flow.ask()
        flow.paste(["{\"edits\": []}"])
        let events = await usage.events
        #expect(asked.suffix(2) == [true, true] && events.contains(.healthShared))
        let phone = FeedbackFlow(
            context: {
                asked.append($0); return context
            }, apply: { _ in }, usage: usage, local: Advisor(isAvailable: true, reply: Self.swap))
        phone.text = "x"
        await phone.ask()
        #expect(asked.last == true)
        #expect(FeedbackView.sees(true, here: false).contains("pain ones"))
        #expect(FeedbackView.sees(false, here: false).contains("Nothing about pain"))
        #expect(FeedbackView.sees(false, here: true).contains("nothing leaves it"))
        #expect(FeedbackView.apply(1) == "Apply 1 change" && FeedbackView.apply(3) == "Apply 3 changes")
        #expect(FeedbackView.dim(true) == 1 && FeedbackView.dim(false) == 0.4)
        FeedbackView(flow: phone, done: {}).toggle(0)()
        await wait { phone.picked.contains(0) }
        #expect(!phone.picked.contains(0))
    }

}

extension PlanAdvice {
    static func decodeForTests(_ text: String, _ context: PlanContext) -> PlanAdvice {
        try! decode(text, context: context)
    }
}
