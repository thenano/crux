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

    @Test func wordsGoOutAndCheckedEditsComeBackToApply() async {
        var applied: [[PlanEdit]] = []
        let flow = FeedbackFlow(context: { _ in context }, apply: { applied.append($0) }, usage: usage)
        #expect(render(flow) && !flow.canAsk)
        await flow.ask()
        #expect(flow.stage == .write)
        flow.text = "Tuesday is too long"
        #expect(render(flow))
        FeedbackView(flow: flow, done: {}).run({ applied.append([]) })()
        for _ in 0..<50 where applied.isEmpty { await Task.yield() }
        applied = []
        await flow.ask()
        guard case .copy(let prompt) = flow.stage else { Issue.record("no prompt"); return }
        #expect(prompt.contains("Tuesday is too long") && render(flow))
        flow.copied()
        #expect(flow.stage == .paste && render(flow))
        flow.paste([
            "{\"edits\": [{\"op\": \"minutes\", \"minutes\": 90}, {\"op\": \"minutes\", \"minutes\": 5}],",
            "\"unsupported\": [\"weekends at the crag\"]}",
        ])
        guard case .review(let advice) = flow.stage else { Issue.record("no review"); return }
        #expect(advice.edits == [.minutes(90)] && advice.rejected == 1 && render(flow))
        await flow.approve()
        #expect(applied == [[.minutes(90)]] && flow.stage == .applied && render(flow))
        await flow.approve()
        #expect(applied.count == 1)
        #expect(await usage.events == [.feedbackAsked])
    }

    @Test func unusableRepliesCanStartAgain() async {
        let flow = FeedbackFlow(context: { _ in context }, apply: { _ in }, usage: usage)
        flow.paste(["nothing useful"])
        #expect(flow.stage == .failed("That reply couldn't be used. Copy the whole reply and paste it again."))
        #expect(render(flow))
        flow.paste([String(repeating: "x", count: 20_001)])
        #expect(flow.stage == .failed("That reply is too long. Copy only Claude's reply."))
        flow.paste(["{\"edits\": [{\"op\": \"remove\", \"slot\": \"x\"}, {\"op\": \"remove\", \"slot\": \"y\"}]}"])
        #expect(render(flow))
        await flow.discard()
        let events = await usage.events
        #expect(flow.stage == .write && events == [.feedbackDiscarded])
        let one = PlanAdvice.decodeForTests("{\"edits\": [{\"op\": \"remove\", \"slot\": \"hang\"}]}", context)
        flow.paste(["{\"edits\": [{\"op\": \"remove\", \"slot\": \"hang\"}]}"])
        #expect(flow.stage == .review(one) && render(flow))
    }

    struct Advisor: PlanAdvisor {
        let isAvailable: Bool
        let reply: PlanAdvice?

        func advise(_ feedback: String, context: PlanContext) async throws -> PlanAdvice {
            guard let reply else { throw PlanAdvice.Failure.unreadable }
            return reply
        }
    }

    @Test func thePhoneReadsItFirst() async {
        let rules = FeedbackFlow(context: { _ in context }, apply: { _ in }, usage: usage)
        rules.text = "Climbing first please"
        await rules.ask()
        #expect(
            rules.stage == .review(PlanAdvice(edits: [.order([.climbing, .strength])], rejected: 0, unsupported: [])))
        let swap = PlanAdvice(edits: [.swap(slot: "hang", to: "repeaters")], rejected: 0, unsupported: [])
        let model = FeedbackFlow(
            context: { _ in context }, apply: { _ in }, usage: usage, local: Advisor(isAvailable: true, reply: swap))
        model.text = "hangs feel stale"
        await model.ask()
        #expect(model.stage == .review(swap) && !model.triedHere && render(model))
        for local in [
            Advisor(isAvailable: false, reply: swap), Advisor(isAvailable: true, reply: nil),
            Advisor(isAvailable: true, reply: PlanAdvice(edits: [], rejected: 0, unsupported: [])),
        ] {
            let flow = FeedbackFlow(context: { _ in context }, apply: { _ in }, usage: usage, local: local)
            flow.text = "hangs feel stale"
            await flow.ask()
            guard case .copy = flow.stage else { Issue.record("no handoff"); continue }
            #expect(flow.triedHere && render(flow))
        }
        let events = await usage.events
        #expect(events.contains(.feedbackRules) && events.contains(.feedbackOnDevice))
    }

    @Test func thinkingShowsWhileTheModelReads() async {
        struct Slow: PlanAdvisor {
            let isAvailable = true
            func advise(_ feedback: String, context: PlanContext) async throws -> PlanAdvice {
                try await Task.sleep(for: .seconds(5))
                throw CancellationError()
            }
        }
        let flow = FeedbackFlow(context: { _ in context }, apply: { _ in }, usage: usage, local: Slow())
        flow.text = "hangs feel stale"
        let task = Task { await flow.ask() }
        for _ in 0..<100 where flow.stage != .thinking { await Task.yield() }
        #expect(flow.stage == .thinking && render(flow))
        task.cancel()
        await task.value
    }

    @Test func describesEachEditInPlainWords() {
        let d = { FeedbackFlow.describe($0, in: context) }
        #expect(d(.remove(slot: "hang")) == "Remove Max hangs" && d(.remove(slot: "x")) == "Remove x")
        #expect(d(.swap(slot: "hang", to: "repeaters")) == "Swap Max hangs for Repeaters")
        #expect(d(.swap(slot: "hang", to: "y")) == "Swap Max hangs for y")
        #expect(d(.minutes(90)) == "Sessions 1 h 30" && d(.days([.saturday, .tuesday])) == "Train Tue, Sat")
        #expect(d(.order([.climbing, .strength])) == "Climbing first" && d(.order([.strength])) == "Strength first")
        #expect(d(.lacks("dumbbell")) == "No dumbbell at Gym" && d(.place(.saturday, "Crag")) == "Saturdays at Crag")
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
        #expect(asked == [true, false, false])
        await flow.discard()
        flow.includeHealth = true
        #expect(render(flow))
        await flow.ask()
        flow.paste(["{\"edits\": []}"])
        let events = await usage.events
        #expect(asked.suffix(2) == [true, true] && events.contains(.healthShared))
        let plain = FeedbackFlow(
            context: {
                asked.append($0); return context
            }, apply: { _ in }, usage: usage)
        plain.text = "x"
        plain.includeHealth = true
        await plain.ask()
        #expect(asked.last == false)
        #expect(
            FeedbackView.sees(true).contains("pain ones") && FeedbackView.sees(false).contains("Nothing about pain"))
    }

}

extension PlanAdvice {
    static func decodeForTests(_ text: String, _ context: PlanContext) -> PlanAdvice {
        try! decode(text, context: context)
    }
}
