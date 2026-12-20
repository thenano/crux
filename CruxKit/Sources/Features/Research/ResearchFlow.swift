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
    let direct: (any Researcher)?
    let handoff: any ResearchHandoff
    let usage: any UsageCounter
    /// Saves the Program and attaches it to the goal; false if it couldn't.
    let approved: (Goal, Program) async -> Bool
    public private(set) var stage = Stage.choose
    /// The direct run's current step, and when it began.
    public private(set) var progress: ResearchStep?
    public private(set) var startedAt: Date?
    let now: () -> Date
    var waiting: (any PastedResearch)?

    public init(
        goal: Goal, health: Bool = false, request: ResearchRequest, injured: Set<Region>, direct: (any Researcher)?,
        handoff: any ResearchHandoff, usage: any UsageCounter, now: @escaping () -> Date = Date.init,
        approved: @escaping (Goal, Program) async -> Bool
    ) {
        self.now = now
        self.goal = goal
        self.health = health
        self.request = request
        self.injured = injured
        self.direct = direct
        self.handoff = handoff
        self.usage = usage
        self.approved = approved
    }

    /// One flow per goal, so the app can present it as a sheet.
    public nonisolated var id: Goal.ID { goal.id }

    public var canResearchDirectly: Bool { direct != nil }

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
        guard let direct, mayShare else { return }
        await usage.record(.researchDirect)
        stage = .working
        startedAt = now()
        let (steps, report) = AsyncStream.makeStream(of: ResearchStep.self)
        let watching = Task { for await step in steps { reached(step) } }
        defer { progress = nil }
        do {
            let program = try await direct.research(request) { report.yield($0) }
            report.finish()
            await watching.value
            AIFailure.log.info("Research done after \(self.elapsed) s")
            stage = spared(program)
        } catch {
            report.finish()
            await watching.value
            AIFailure.log.info("Research stopped after \(self.elapsed) s")
            stage = .failed(Self.reason(for: error))
        }
    }

    func reached(_ step: ResearchStep) {
        progress = step
        AIFailure.log.info("Research step after \(self.elapsed) s: \(String(describing: step))")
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
    public func copied() {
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
        stage = .choose
    }

    /// The result, minus anything unsafe alongside the user's rehab.
    func spared(_ program: Program) -> Stage {
        guard let safe = try? ResearchGate.spare(program, injured: injured) else {
            return .failed("None of it is safe alongside your rehab, so nothing was kept.")
        }
        return .approve(safe)
    }

    static let unusable = Stage.failed(ClaudeApp.unusable)
}
