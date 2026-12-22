import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

struct Failure: Error {}

struct StubResearcher: Researcher {
    let program: Program?
    func research(_ request: ResearchRequest, progress: @escaping @Sendable (ResearchStep) -> Void) async throws
        -> Program
    {
        guard let program else { throw Failure() }
        return program
    }
}

struct ThrowingResearcher: Researcher {
    let error: any Error
    func research(_ request: ResearchRequest, progress: @escaping @Sendable (ResearchStep) -> Void) async throws
        -> Program
    { throw error }
}

struct StubPasted: PastedResearch {
    let program: Program?
    func reviewPrompt() throws -> String { "review this" }
    func finish(review: String, for request: ResearchRequest) throws -> Program {
        guard let program, review == "ok" else { throw Failure() }
        return program
    }
}

/// Holds research open until released, so the working stage can be seen.
final class Gate: Researcher, @unchecked Sendable {
    let program: Program
    let (opened, open) = AsyncStream<Void>.makeStream()
    init(program: Program) { self.program = program }
    func research(_ request: ResearchRequest, progress: @escaping @Sendable (ResearchStep) -> Void) async throws
        -> Program
    {
        progress(.reading)
        progress(.checking(done: 0, of: 2))
        for await _ in opened { break }
        try Task.checkCancellation()
        return program
    }
}

@MainActor final class RecordingBackground: Backgrounding {
    var title: String?
    var status: (@MainActor () -> BackgroundStatus)?
    var expired: (@MainActor () -> Void)?
    let job = RecordedJob()

    func begin(
        title: String, status: @escaping @MainActor () -> BackgroundStatus, expired: @escaping @MainActor () -> Void
    ) -> any BackgroundJob {
        self.title = title
        self.status = status
        self.expired = expired
        return job
    }
}

@MainActor final class RecordedJob: BackgroundJob {
    var ended: Bool?
    func end(success: Bool) { ended = success }
}

/// Each read is a second later than the last.
final class Ticking: @unchecked Sendable {
    var seconds = -1.0
    func next() -> Date {
        seconds += 1
        return Date(timeIntervalSince1970: seconds)
    }
}

struct StubHandoff: ResearchHandoff {
    let program: Program?
    func prompt(for request: ResearchRequest) throws -> String {
        guard !request.goal.isEmpty else { throw Failure() }
        return "research \(request.goal)"
    }
    func paste(_ reply: String) async throws -> any PastedResearch {
        guard reply == "json" else { throw Failure() }
        return StubPasted(program: program)
    }
}

@MainActor
struct ResearchFlowTests {
    let goal = Goal(id: UUID(), text: "surf pop-up", role: .primary)
    let program = Program(
        id: UUID(), goal: "Surf pop-up", exercises: [TodayModelTests.hang], phases: [],
        claims: [
            Claim(statement: "Hangs build pop-up power", exerciseIDs: ["hang"], sourceIDs: ["s"], grade: .moderate)
        ],
        sources: [
            Source(
                id: "s", title: "Pop-up power", authors: ["A"], year: 2020, kind: .rct, peerReviewed: true,
                verification: .resolved)
        ])
    let usage = FakeUsage()
    let request = ResearchRequest(goal: "surf pop-up", experience: .new, ageBand: .adult)

    func flow(
        direct: (any Researcher)?, request: ResearchRequest? = nil, injured: Set<Region> = [],
        approved: @escaping (Goal, Program) async -> Bool = { _, _ in true },
        now: @escaping () -> Date = { .distantPast }, background: (any Backgrounding)? = nil
    ) -> ResearchFlow {
        ResearchFlow(
            goal: goal, request: request ?? self.request, injured: injured, direct: direct,
            handoff: StubHandoff(program: program), usage: usage, now: now, background: background,
            approved: approved)
    }

    @Test func withAKeyResearchRunsThenWaitsForApproval() async {
        var saved: [(Goal, Program)] = []
        let f = flow(direct: StubResearcher(program: program)) {
            saved.append(($0, $1))
            return true
        }
        #expect(f.stage == .choose && f.canResearchDirectly && f.id == goal.id)
        await f.researchDirectly()
        #expect(f.stage == .approve(program) && saved.isEmpty)
        await f.approve()
        #expect(f.stage == .saved && saved.map(\.0) == [goal] && saved.map(\.1) == [program])
        #expect(await usage.events == [.researchDirect, .researchApproved])
    }

    @Test func aKeyAddedOnTheScreenLetsResearchRunThere() async {
        let keys = FakeKeys()
        let key = AIKey(keys: keys, usage: usage)
        let f = ResearchFlow(
            goal: goal, request: request, injured: [],
            direct: keys.key == nil ? nil : StubResearcher(program: program), key: key,
            handoff: StubHandoff(program: program), usage: usage, approved: { _, _ in true })
        let view = ResearchView(flow: f) {}
        #expect(!f.canResearchDirectly && !f.addingKey && ImageRenderer(content: view.stage).cgImage != nil)
        await f.addKey()
        #expect(f.addingKey && ImageRenderer(content: view.stage).cgImage != nil)
        key.draft = "sk-ant-api03-abcdefghijklmnop"
        await key.save()
        #expect(f.canResearchDirectly && ImageRenderer(content: view.stage).cgImage != nil)
        await f.researchDirectly()
        #expect(f.stage == .approve(program))
        #expect(await usage.events == [.aiKeyOpened, .aiKeySaved, .researchDirect])
    }

    @Test func withoutAKeyTheClaudeAppDoesItInTwoPastes() async {
        let f = flow(direct: nil)
        #expect(!f.canResearchDirectly)
        await f.researchDirectly()
        #expect(f.stage == .choose)
        await f.useClaudeApp()
        #expect(f.stage == .copy("research surf pop-up"))
        await f.copied()
        #expect(f.stage == .pasteResearch)
        await f.paste(["json"])
        #expect(f.stage == .copy("review this"))
        await f.copied()
        #expect(f.stage == .pasteReview)
        await f.paste(["ok"])
        #expect(f.stage == .approve(program))
        await f.discard()
        #expect(f.stage == .choose)
        #expect(await usage.events == [.researchHandoff, .replyReady, .replyReady, .researchDiscarded])
    }

    @Test func backgroundShowsProgressAndEnds() async throws {
        let gate = Gate(program: program)
        let background = RecordingBackground()
        let f = flow(direct: gate, now: Ticking().next, background: background)
        let running = Task { await f.researchDirectly() }
        await wait { f.progress != .checking(done: 0, of: 2) }
        #expect(background.title == "Researching surf pop-up")
        let status = try #require(background.status?())
        #expect(status.fraction > 0.6 && status.fraction < 0.7)
        #expect(status.subtitle == "Step 2 of 3 · Checking sources · 1 of 2")
        gate.open.yield()
        await running.value
        #expect(f.stage == .approve(program) && background.job.ended == true)
    }

    @Test func iOSStoppingTheRunSaysSo() async {
        let gate = Gate(program: program)
        let background = RecordingBackground()
        let f = flow(direct: gate, background: background)
        let running = Task { await f.researchDirectly() }
        await wait { f.progress == nil }
        background.expired?()
        await running.value
        #expect(f.stage == .failed("iOS stopped research in the background. Try again."))
        #expect(background.job.ended == false)
    }

    @Test func progressCreepsWithinEachStep() {
        let f = flow(direct: nil, now: Ticking().next)
        #expect(f.status == BackgroundStatus(fraction: 0, subtitle: "Starting"))
        f.reached(.reading)
        #expect(f.status.fraction > 0 && f.status.fraction < 0.6)
        f.reached(.reviewing)
        #expect(f.status.fraction > 0.8 && f.status.fraction < 1)
    }

    @Test func keepingGoingLeavesTheScreen() async {
        var left = false
        let view = ResearchView(flow: flow(direct: nil)) { left = true }
        await view.keepGoing()
        let events = await usage.events
        #expect(left && events == [.researchBackground])
    }

    @Test func stepsAndElapsedReadPlainly() {
        #expect(ResearchFlow.describe(.reading) == "Step 1 of 3 · Claude is reading studies")
        #expect(ResearchFlow.describe(.checking(done: 3, of: 12)) == "Step 2 of 3 · Checking sources · 4 of 12")
        #expect(ResearchFlow.describe(.reviewing) == "Step 3 of 3 · A second pass grades the evidence")
        #expect(ResearchView.elapsed(59) == "Under a minute so far" && ResearchView.elapsed(185) == "3 min so far")
        #expect(flow(direct: nil).elapsed == 0)
    }

    @Test func directFailureSaysWhy() async {
        let f = flow(direct: ThrowingResearcher(error: AIError.badKey))
        await f.researchDirectly()
        #expect(f.stage == .failed("Claude didn't accept your key. Check it in Settings."))
    }

    @Test(arguments: [
        (AIError.badKey as any Error, "Claude didn't accept your key. Check it in Settings."),
        (AIError.http(429, "rate"), "Claude is busy. Try again in a minute."),
        (AIError.http(529, ""), "Claude is busy. Try again in a minute."),
        (AIError.http(400, "Your credit balance is too low."), "Claude said: Your credit balance is too low. (400)"),
        (AIError.http(404, ""), "Claude returned error 404. Try again, or use the Claude app."),
        (AIError.refused, "Claude declined this goal. Reword it, or use the Claude app."),
        (AIError.truncated, "Claude's answer ran too long. Try again, or use the Claude app."),
        (AIError.tooManyPauses, "Claude's answer ran too long. Try again, or use the Claude app."),
        (AIError.noAnswer, "Claude sent no answer. Try again, or use the Claude app."),
        (
            GateError.noSupportedExercises,
            "Nothing passed the safety checks, so nothing was kept. Try again, or use the Claude app."
        ),
        (
            URLError(.networkConnectionLost),
            "The connection dropped. Keep Crux open and online until it's done, then try again."
        ),
        (
            DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "")),
            "Claude's answer couldn't be read. Try again, or use the Claude app."
        ),
        (Failure(), "Research didn't finish. Try again, or use the Claude app."),
    ])
    func failureReasons(error: any Error, reason: String) {
        #expect(ResearchFlow.reason(for: error) == reason)
    }

    @Test func failuresSayWhatWentWrongAndCanRestart() async {
        let f = flow(direct: StubResearcher(program: nil))
        await f.researchDirectly()
        #expect(f.stage == .failed("Research didn't finish. Try again, or use the Claude app."))
        await f.discard()
        await f.useClaudeApp()
        await f.copied()
        await f.paste(["not json"])
        #expect(f.stage == .failed("That reply couldn't be used. Copy the whole reply and paste it again."))
        let g = flow(direct: nil)
        await g.useClaudeApp()
        await g.copied()
        await g.paste(["json"])
        await g.copied()
        await g.paste(["bad"])
        #expect(g.stage == .failed("That reply couldn't be used. Copy the whole reply and paste it again."))
        await g.paste([])
        await g.copied()
        await g.approve()
        #expect(g.stage == .pasteReview)
        await g.paste(["ok"])
        #expect(g.stage == .approve(program))
    }

    @Test func unsafeResultsAndFailedSavesAreNotKept() async {
        let unsafe = flow(direct: StubResearcher(program: program), injured: [.fingers])
        await unsafe.researchDirectly()
        #expect(unsafe.stage == .failed("None of it is safe alongside your rehab, so nothing was kept."))
        let unsaved = flow(direct: StubResearcher(program: program)) { _, _ in false }
        await unsaved.researchDirectly()
        await unsaved.approve()
        #expect(unsaved.stage == .failed("It couldn't be saved. Try again."))
        #expect(await usage.events == [.researchDirect, .researchDirect])
        let noPrompt = flow(direct: nil, request: ResearchRequest(goal: "", experience: .new, ageBand: .adult))
        await noPrompt.useClaudeApp()
        #expect(noPrompt.stage == ResearchFlow.unusable)
    }

    @Test func rendersEveryStage() async {
        let f = flow(direct: StubResearcher(program: program))
        var stages: [ResearchFlow.Stage] = []
        func snap() {
            stages.append(f.stage)
            #expect(
                ImageRenderer(content: ResearchView(flow: f, done: {}).frame(width: 390, height: 844)).cgImage != nil)
        }
        snap()
        await f.useClaudeApp()
        snap()
        await f.copied()
        snap()
        await f.discard()
        await f.researchDirectly()
        snap()
        await f.approve()
        snap()
        let g = flow(direct: StubResearcher(program: nil))
        await g.researchDirectly()
        #expect(ImageRenderer(content: ResearchView(flow: g, done: {}).frame(width: 390, height: 844)).cgImage != nil)
        await g.discard()
        await g.useClaudeApp()
        await g.copied()
        await g.paste(["json"])
        await g.copied()
        #expect(ImageRenderer(content: ResearchView(flow: g, done: {}).frame(width: 390, height: 844)).cgImage != nil)
        #expect(stages.count == 5)
        #expect(ResearchView.step(1).hasPrefix("Step 1") && ResearchView.step(2).contains("sources"))
    }

    @Test func showsWorkWhileResearching() async {
        let gate = Gate(program: program)
        let clock = Ticking()
        let f = flow(direct: gate, now: clock.next)
        let running = Task { await f.researchDirectly() }
        await wait { f.progress != .checking(done: 0, of: 2) }
        #expect(f.stage == .working && f.startedAt == Date(timeIntervalSince1970: 0) && f.elapsed > 0)
        #expect(ImageRenderer(content: ResearchView(flow: f, done: {}).frame(width: 390, height: 844)).cgImage != nil)
        gate.open.yield()
        await running.value
        #expect(f.stage == .approve(program) && f.progress == nil)
    }

    @Test func viewActionsReachTheFlow() async throws {
        let f = flow(direct: nil)
        var left = false
        let view = ResearchView(flow: f) { left = true }
        var ran = false
        run { ran = true }()
        view.paste(["json"])
        view.later()
        await view.leave().value
        await wait { !ran }
        #expect(left)
        #expect(await usage.events.contains(.researchLater))
    }

    @Test func aPainGoalSendsNothingUntilTheUserAgrees() async {
        let f = ResearchFlow(
            goal: goal, health: true, request: request, injured: [], direct: StubResearcher(program: program),
            handoff: StubHandoff(program: program), usage: usage, approved: { _, _ in true })
        #expect(f.health && !f.mayShare)
        #expect(ImageRenderer(content: ResearchView(flow: f, done: {}).frame(width: 390, height: 844)).cgImage != nil)
        await f.researchDirectly()
        await f.useClaudeApp()
        let before = await usage.events
        #expect(f.stage == .choose && !before.contains(.researchDirect))
        await f.consent()
        #expect(f.mayShare && f.consented)
        #expect(ImageRenderer(content: ResearchView(flow: f, done: {}).frame(width: 390, height: 844)).cgImage != nil)
        await f.researchDirectly()
        let after = await usage.events
        #expect(f.stage == .approve(program) && after.contains(.healthShared))
        #expect(ResearchView.sees(health: true).contains("health information"))
        #expect(ResearchView.sees(health: false).contains("Nothing about injuries"))
        #expect(!flow(direct: nil).health && flow(direct: nil).mayShare)
    }

    @Test func theClaudeAppRoundsAreNumbered() async {
        let f = flow(direct: nil)
        #expect(f.step == nil)
        await f.useClaudeApp()
        #expect(f.step == 1)
        await f.copied()
        #expect(f.step == 1)
        await f.paste(["json"])
        #expect(f.step == 2)
        #expect(ImageRenderer(content: ResearchView(flow: f, done: {}).frame(width: 390, height: 844)).cgImage != nil)
        await f.copied()
        #expect(f.stage == .pasteReview && f.step == 2)
    }
}
