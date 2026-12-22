import Domain
import Foundation
import Observation

/// Research for a typed goal no seed fits (design 15): straight through the user's key, or by two pastes through the
/// Claude app. Either way the result waits for the user's approval before it is saved.
@MainActor
@Observable
public final class ResearchFlow: Identifiable {
    public enum Stage: Hashable {
        case choose, working
        case copy(String)
        case pasteResearch, pasteReview
        case approve(Program)
        case failed(String)
        case saved
    }

    public let goal: Goal
    /// A pain goal: its text is health data, so nothing is sent until the user agrees, each time.
    public let health: Bool
    public private(set) var consented = false
    let request: ResearchRequest
    /// Never sent: results are checked against it here.
    let injured: Set<Region>
    /// Asked each time: a key added on this screen makes one.
    let direct: () -> (any Researcher)?
    /// Where a key can be added without leaving; nil hides that.
    let key: AIKey?
    public private(set) var addingKey = false
    let handoff: any ResearchHandoff
    let usage: any UsageCounter
    /// Saves the Program and attaches it to the goal; false if it couldn't.
    let approved: (Goal, Program) async -> Bool
    public private(set) var stage = Stage.choose
    /// The direct run's current step, and when it began.
    public private(set) var progress: ResearchStep?
    public private(set) var startedAt: Date?
    var stepAt: Date?
    let now: () -> Date
    let background: (any Backgrounding)?
    var running: Task<Program, any Error>?
    /// iOS stopped the run while Crux was in the background.
    var expired = false
    var waiting: (any PastedResearch)?

    public init(
        goal: Goal, health: Bool = false, request: ResearchRequest, injured: Set<Region>,
        direct: @autoclosure @escaping () -> (any Researcher)?, key: AIKey? = nil, handoff: any ResearchHandoff,
        usage: any UsageCounter, now: @escaping () -> Date = Date.init,
        background: (any Backgrounding)? = nil, approved: @escaping (Goal, Program) async -> Bool
    ) {
        self.now = now
        self.background = background
        self.goal = goal
        self.health = health
        self.request = request
        self.injured = injured
        self.direct = direct
        self.key = key
        self.handoff = handoff
        self.usage = usage
        self.approved = approved
    }

    /// One flow per goal, so the app can present it as a sheet.
    public nonisolated var id: Goal.ID { goal.id }

    public var canResearchDirectly: Bool {
        // Read so the screen updates once a key is saved.
        _ = key?.saved
        return direct() != nil
    }

    public func addKey() async {
        addingKey = true
        await usage.record(.aiKeyOpened)
    }

    /// Which of the Claude app's two rounds is on screen: 1 writes the program, 2 checks its sources.
    public var step: Int? {
        switch stage {
        case .copy: waiting == nil ? 1 : 2
        case .pasteResearch: 1
        case .pasteReview: 2
        default: nil
        }
    }
    /// Research may start: not a pain goal, or the user agreed to share it.
    public var mayShare: Bool { !health || consented }

    public func consent() async {
        consented = true
        await usage.record(.healthShared)
    }

    public func researchDirectly() async {
        guard let direct = direct(), mayShare else { return }
        await usage.record(.researchDirect)
        stage = .working
        startedAt = now()
        stepAt = startedAt
        expired = false
        let job = background?.begin(
            title: health ? "Researching your goal" : "Researching \(goal.text)", status: { self.status },
            expired: { self.expire() })
        let (steps, report) = AsyncStream.makeStream(of: ResearchStep.self)
        let watching = Task { for await step in steps { reached(step) } }
        let run = Task { try await direct.research(request) { report.yield($0) } }
        running = run
        defer {
            progress = nil
            running = nil
        }
        do {
            let program = try await run.value
            report.finish()
            await watching.value
            AIFailure.log.info("Research done after \(self.elapsed) s")
            job?.end(success: true)
            stage = spared(program)
        } catch {
            report.finish()
            await watching.value
            AIFailure.log.info("Research stopped after \(self.elapsed) s")
            job?.end(success: false)
            stage = .failed(expired ? "iOS stopped research in the background. Try again." : Self.reason(for: error))
        }
    }

    func reached(_ step: ResearchStep) {
        progress = step
        stepAt = now()
        AIFailure.log.info("Research step after \(self.elapsed) s: \(String(describing: step))")
    }

    func expire() {
        expired = true
        running?.cancel()
    }

    /// For the system's progress: each step creeps toward its share, so a long Claude call never looks stalled.
    var status: BackgroundStatus {
        let (start, span, seconds): (Double, Double, Double) =
            switch progress {
            case .checking(let done, let total): (0.6 + 0.2 * Double(done) / Double(total), 0.2 / Double(total), 10)
            case .reviewing: (0.8, 0.2, 90)
            case .reading, nil: (0, 0.6, 240)
            }
        let t = stepAt.map { now().timeIntervalSince($0) } ?? 0
        return BackgroundStatus(
            fraction: start + span * (1 - exp(-t / seconds)), subtitle: stepText)
    }

    /// The current step in words.
    public var stepText: String { progress.map(Self.describe) ?? "Starting" }

    public static func describe(_ step: ResearchStep) -> String {
        switch step {
        case .reading: "Step 1 of 3 · Claude is reading studies"
        case .checking(let done, let total): "Step 2 of 3 · Checking sources · \(done + 1) of \(total)"
        case .reviewing: "Step 3 of 3 · A second pass grades the evidence"
        }
    }

    /// The user leaves the working screen; research carries on.
    public func keepGoing() async {
        await usage.record(.researchBackground)
    }

    /// Whole seconds since the direct run began.
    var elapsed: Int { startedAt.map { Int(now().timeIntervalSince($0)) } ?? 0 }

    /// What to tell the user about a failed direct run.
    static func reason(for error: any Error) -> String {
        let retry = "Try again, or use the Claude app."
        if error is GateError { return "Nothing passed the safety checks, so nothing was kept. \(retry)" }
        return AIFailure.reason(
            for: error, retry: retry, refused: "Claude declined this goal. Reword it, or use the Claude app.",
            otherwise: "Research didn't finish.")
    }

    public func useClaudeApp() async {
        guard mayShare else { return }
        await usage.record(.researchHandoff)
        waiting = nil
        stage = (try? handoff.prompt(for: request)).map(Stage.copy) ?? Self.unusable
    }

    /// The prompt is on its way to the Claude app; next comes its reply.
    public func copied() async {
        await usage.record(.replyReady)
        stage = waiting == nil ? .pasteResearch : .pasteReview
    }

    public func paste(_ strings: [String]) async {
        let reply = strings.joined(separator: "\n")
        guard let waiting else {
            do {
                let next = try await handoff.paste(reply)
                waiting = next
                stage = .copy(try next.reviewPrompt())
            } catch {
                stage = Self.unusable
            }
            return
        }
        guard let program = try? waiting.finish(review: reply, for: request) else {
            stage = Self.unusable
            return
        }
        stage = spared(program)
    }

    public func approve() async {
        guard case .approve(let program) = stage else { return }
        guard await approved(goal, program) else {
            stage = .failed("It couldn't be saved. Try again.")
            return
        }
        await usage.record(.researchApproved)
        stage = .saved
    }

    /// Skipped for now; Today keeps a row for this goal.
    public func later() async {
        await usage.record(.researchLater)
    }

    public func discard() async {
        if case .approve = stage { await usage.record(.researchDiscarded) }
        waiting = nil
        consented = false
        stage = .choose
    }

    /// The goal is gone (deleted, or taken off the plan): stop asking Claude about it.
    func cancel() { running?.cancel() }

    /// The result, minus anything unsafe alongside the user's rehab.
    func spared(_ program: Program) -> Stage {
        guard let safe = try? ResearchGate.spare(program, injured: injured) else {
            return .failed("None of it is safe alongside your rehab, so nothing was kept.")
        }
        return .approve(safe)
    }

    static let unusable = Stage.failed(ClaudeApp.unusable)
}
