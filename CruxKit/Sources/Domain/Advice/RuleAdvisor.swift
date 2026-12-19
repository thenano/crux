import Foundation

/// Plan feedback the app can read without a model: order, session length, volume, missing equipment, removing a
/// named exercise. Anything else goes to the on-device model, then the Claude app. Same gate as the model's edits.
public struct RuleAdvisor: Sendable {
    public init() {}

    public func advise(_ feedback: String, context: PlanContext) -> [PlanEdit] {
        let text = feedback.lowercased().replacingOccurrences(of: "’", with: "'")
        func says(_ phrases: String...) -> Bool { phrases.contains { text.contains($0) } }
        var edits: [PlanEdit] = []
        if says("climb first", "climbing first") { edits.append(.order([.climbing, .strength])) }
        if says("strength first") { edits.append(.order([.strength, .climbing])) }
        if says("shorter session", "less time", "too long"),
            let n = context.minuteChoices.filter({ $0 < context.minutes }).max()
        {
            edits.append(.minutes(n))
        }
        if says("longer session", "more time"), let n = context.minuteChoices.filter({ $0 > context.minutes }).min() {
            edits.append(.minutes(n))
        }
        if says("too much", "too hard", "fewer sets", "less volume") { edits.append(.sets(context.sets - 1)) }
        if says("too easy", "more sets", "more volume") { edits.append(.sets(context.sets + 1)) }
        if says("no ", "don't have", "dont have", "without", "broken") {
            edits += context.equipment.sorted().filter { text.contains(Equipment.label($0).lowercased()) }.map(
                PlanEdit.lacks)
        }
        if says("remove", "drop", "hate", "don't like", "dont like", "skip") {
            edits += context.slots.filter { text.contains($0.name.lowercased()) }.map { .remove(slot: $0.id) }
        }
        var kept: [PlanEdit] = []
        for edit in edits where context.allows(edit) && !kept.contains(edit) { kept.append(edit) }
        return kept
    }
}

/// Turns the user's words into gated edits (Strategy: on-device model, Claude).
public protocol PlanAdvisor: Sendable {
    var isAvailable: Bool { get }
    func advise(_ feedback: String, context: PlanContext) async throws -> PlanAdvice
}
