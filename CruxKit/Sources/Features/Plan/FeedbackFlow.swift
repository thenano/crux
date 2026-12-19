import Domain
import Foundation
import Observation

/// Plan feedback (design D): the user's words go to the Claude app with the plan in brief; its reply comes back by
/// paste, through the gate, as edits the user applies or discards. Pain goals' exercises leave only when the user
/// includes them, each time; conditions never do.
@MainActor @Observable
public final class FeedbackFlow {
    public enum Stage: Equatable {
        case write, copy(String), paste
        case review(PlanAdvice)
        case failed(String)
        case applied
    }

    public var text = ""
    public private(set) var stage = Stage.write
    /// The plan has pain exercises the user may include.
    public let health: Bool
    /// Off by default, every time.
    public var includeHealth = false
    /// What was sent, so the reply is read against the same slots.
    var sent: Bool?
    let context: (Bool) -> PlanContext
    let apply: ([PlanEdit]) async -> Void
    let usage: any UsageCounter

    public init(
        health: Bool = false, context: @escaping (Bool) -> PlanContext, apply: @escaping ([PlanEdit]) async -> Void,
        usage: any UsageCounter
    ) {
        self.health = health
        self.context = context
        self.apply = apply
        self.usage = usage
    }

    public var canAsk: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public func ask() async {
        guard canAsk else { return }
        let shared = health && includeHealth
        sent = shared
        stage = .copy(PlanAdvice.prompt(feedback: String(text.prefix(2_000)), context: context(shared)))
        await usage.record(.feedbackAsked)
        if shared { await usage.record(.healthShared) }
    }

    public func copied() { stage = .paste }

    public func paste(_ strings: [String]) {
        do {
            stage = .review(
                try PlanAdvice.decode(strings.joined(separator: "\n"), context: context(sent ?? false)))
        } catch .tooLong {
            stage = .failed("That reply is too long. Copy only Claude's reply.")
        } catch {
            stage = .failed("That reply couldn't be used. Copy the whole reply and paste it again.")
        }
    }

    public func approve() async {
        guard case .review(let advice) = stage else { return }
        await apply(advice.edits)
        stage = .applied
    }

    public func discard() async {
        stage = .write
        await usage.record(.feedbackDiscarded)
    }

    /// "Swap Max hangs for Repeaters", "Sessions 1 h 30", "Train Tue, Sat".
    public static func describe(_ edit: PlanEdit, in context: PlanContext) -> String {
        let name = { (slot: Exercise.ID) in context.slots.first { $0.id == slot }?.name ?? slot }
        switch edit {
        case .remove(let slot): return "Remove \(name(slot))"
        case .swap(let slot, let to):
            let target = context.slots.first { $0.id == slot }?.alternatives.first { $0.id == to }?.name ?? to
            return "Swap \(name(slot)) for \(target)"
        case .minutes(let n): return "Sessions \(Onboarding.label(minutes: n))"
        case .days(let days): return "Train " + days.sorted().map(DayMark.short).joined(separator: ", ")
        case .order(let parts): return parts.first == .climbing ? "Climbing first" : "Strength first"
        case .lacks(let item): return "No \(Equipment.label(item).lowercased()) at \(context.place)"
        case .place(let day, let name): return "\(DayMark.long(day))s at \(name)"
        case .sets(let n): return Self.sets(n)
        }
    }

    public static func sets(_ n: Int) -> String {
        switch n {
        case ..<0: "\(-n) set\(n == -1 ? "" : "s") fewer on each exercise"
        case 0: "Back to the planned sets"
        default: "\(n) set\(n == 1 ? "" : "s") more on each exercise"
        }
    }
}
