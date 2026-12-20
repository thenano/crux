import Domain
import Foundation
import Observation
import os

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
    var waiting: (any PastedResearch)?

    public init(
        goal: Goal, health: Bool = false, request: ResearchRequest, injured: Set<Region>, direct: (any Researcher)?,
        handoff: any ResearchHandoff, usage: any UsageCounter, approved: @escaping (Goal, Program) async -> Bool
    ) {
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
        do {
            stage = spared(try await direct.research(request))
        } catch {
            Self.log.error("Research failed: \(String(describing: error), privacy: .private)")
            stage = .failed(Self.reason(for: error))
        }
    }

    static let log = Logger(subsystem: "Crux", category: "research")

    /// What to tell the user about a failed direct run.
    static func reason(for error: any Error) -> String {
        let retry = "Try again, or use the Claude app."
        switch error {
        case AIError.badKey: return "Claude didn't accept your key. Check it in Settings."
        case AIError.http(let status, _) where status == 429 || status >= 500:
            return "Claude is busy. Try again in a minute."
        case AIError.http(let status, let message) where !message.isEmpty: return "Claude said: \(message) (\(status))"
        case AIError.http(let status, _): return "Claude returned error \(status). \(retry)"
        case AIError.refused: return "Claude declined this goal. Reword it, or use the Claude app."
        case AIError.truncated, AIError.tooManyPauses: return "Claude's answer ran too long. \(retry)"
        case AIError.noAnswer: return "Claude sent no answer. \(retry)"
        case is GateError: return "Nothing passed the safety checks, so nothing was kept. \(retry)"
        case is URLError: return "The connection dropped. Keep Crux open and online until it's done, then try again."
        case is DecodingError: return "Claude's answer couldn't be read. \(retry)"
        default: return "Research didn't finish. \(retry)"
        }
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
