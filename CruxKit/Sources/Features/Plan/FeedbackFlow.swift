import Domain
import Foundation
import Observation

/// Plan feedback: the user's words go to the on-device model when the phone has one, else to Claude (the API with the
/// user's key, or the Claude app by copy and paste). After the phone's answer the user can still ask Claude. Every path
/// goes through the gate; the user sees each change under the day it touches and ticks the ones to apply. Pain goals'
/// exercises leave the phone only when the user includes them, each time; conditions never do.
@MainActor @Observable
public final class FeedbackFlow: Identifiable {
    public enum Stage: Equatable {
        case write, thinking(Source), copy(String), paste
        case review(PlanAdvice, Source)
        case failed(String)
        case applied
    }

    /// Who read the words.
    public enum Source: Equatable, Sendable {
        case phone, claude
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
    let preview: ([PlanEdit], Set<Int>) -> [DayChange]
    let usage: any UsageCounter
    let local: (any PlanAdvisor)?
    let claude: (any PlanAdvisor)?
    /// The changes on review, one day each; the ticked ones by index.
    public private(set) var edits: [PlanEdit] = []
    public private(set) var picked: Set<Int> = []
    /// The days the changes touch, with the ticked ones applied to the minutes; kept, as each costs plan rebuilds.
    public private(set) var changes: [DayChange] = []
    /// What the phone model reads, pain work included (it never leaves); nil without one.
    let here: PlanContext?

    public init(
        health: Bool = false, context: @escaping (Bool) -> PlanContext, apply: @escaping ([PlanEdit]) async -> Void,
        preview: @escaping ([PlanEdit], Set<Int>) -> [DayChange] = { _, _ in [] }, usage: any UsageCounter,
        local: (any PlanAdvisor)? = nil, claude: (any PlanAdvisor)? = nil
    ) {
        self.local = local
        self.claude = claude
        self.health = health
        self.context = context
        self.apply = apply
        self.preview = preview
        self.usage = usage
        here = local?.isAvailable == true ? context(true) : nil
    }

    public var canAsk: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The phone reads it when it can and the words name what to change; else Claude does.
    public var readsHere: Bool { here.map { !PlanAdvice.needsJudgement(words, context: $0) } ?? false }

    var words: String { String(text.prefix(PlanAdvice.maxFeedback)) }

    public func ask() async {
        guard canAsk else { return }
        guard readsHere, let local, let here else { return await askClaude() }
        stage = .thinking(.phone)
        let advice =
            (try? await local.advise(words, context: here)) ?? .none
        sent = true
        review(advice, by: .phone, context: here)
        await usage.record(.feedbackOnDevice)
    }

    /// Claude: with the user's key, straight away; without one, the Claude app.
    public func askClaude() async {
        guard canAsk else { return }
        let shared = health && includeHealth
        if let claude, claude.isAvailable {
            stage = .thinking(.claude)
            sent = shared
            do {
                let context = context(shared)
                review(try await claude.advise(words, context: context), by: .claude, context: context)
            } catch {
                stage = .failed(
                    AIFailure.reason(
                        for: error, retry: "Try again.", refused: "Claude declined this. Reword it and try again.",
                        otherwise: "Claude couldn't answer."))
            }
        } else {
            handoff()
        }
        await usage.record(.feedbackAsked)
        if shared { await usage.record(.healthShared) }
    }

    func review(_ advice: PlanAdvice, by source: Source, context: PlanContext) {
        let advice = advice.scoped(to: words, context: context)
        edits = advice.edits.flatMap(\.perDay).uniqued()
        picked = Set(edits.indices)
        changes = preview(edits, picked)
        stage = .review(advice, source)
    }

    /// The Claude app: the prompt to send, with pain work only when included.
    func handoff() {
        let shared = health && includeHealth
        sent = shared
        stage = .copy(PlanAdvice.prompt(feedback: text, context: context(shared)))
    }

    public func copied() async {
        stage = .paste
        await usage.record(.replyReady)
    }

    func include(health: Bool) {
        includeHealth = health
        Task { [usage] in await usage.record(.healthIncluded) }
    }

    public func paste(_ strings: [String]) {
        do {
            let context = context(sent ?? false)
            review(
                try PlanAdvice.decode(strings.joined(separator: "\n"), context: context), by: .claude,
                context: context)
        } catch .tooLong {
            stage = .failed("That reply is too long. Copy only Claude's reply.")
        } catch {
            stage = .failed(ClaudeApp.unusable)
        }
    }

    public func toggle(_ index: Int) async {
        if !picked.insert(index).inserted { picked.remove(index) }
        changes = preview(edits, picked)
        await usage.record(.feedbackChangeToggled)
    }

    public func approve() async {
        guard case .review = stage else { return }
        await apply(edits.indices.filter(picked.contains).map { edits[$0] })
        stage = .applied
    }

    public func discard() async {
        stage = .write
        edits = []
        picked = []
        changes = []
        await usage.record(.feedbackDiscarded)
    }

    /// "Swap Max hangs for Repeaters", "Sessions 1 h 30", "Train Tue, Sat".
    /// Exercises go by what `day` shows.
    public static func describe(_ edit: PlanEdit, in context: PlanContext, on day: Weekday? = nil) -> String {
        let name = { (slot: Exercise.ID) in context.slots.first { $0.id == slot }?.name(on: day) ?? slot }
        switch edit {
        case .remove(let slot): return "Remove \(name(slot))"
        case .swap(let slot, let to):
            let target = context.slots.first { $0.id == slot }?.alternatives.first { $0.id == to }?.name ?? to
            return "Swap \(name(slot)) for \(target)"
        case .minutes(let n): return "Sessions \(Profile.label(minutes: n))"
        case .days(let days): return "Train " + days.sorted().map(\.short).joined(separator: ", ")
        case .order(let parts): return parts.first == .climbing ? "Climbing first" : "Strength first"
        case .lacks(let item): return "No \(Equipment.label(item).lowercased()) at \(context.place)"
        case .place(let day, let name): return "\(day.name)s at \(name)"
        case .sets(let n): return Self.sets(n)
        case .removeOn(let slot, _): return "Remove \(name(slot))"
        case .removeAs(let slot, let only, _):
            let shown = context.slots.first { $0.id == slot }?.shown.values.first { $0.id == only }
            return "Remove \(shown?.name ?? only)"
        case .swapOn(let slot, let to, _): return describe(.swap(slot: slot, to: to), in: context, on: day)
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

/// One day a set of changes touches: its name, its minutes before and with the ticked changes, and each change by
/// its index in `FeedbackFlow.edits`.
public struct DayChange: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public let edit: Int
        public let text: String

        public init(edit: Int, text: String) {
            self.edit = edit
            self.text = text
        }
    }

    public let title: String
    public let before: Int?
    public let after: Int?
    public let lines: [Line]

    public init(title: String, before: Int?, after: Int?, lines: [Line]) {
        self.title = title
        self.before = before
        self.after = after
        self.lines = lines
    }
}
