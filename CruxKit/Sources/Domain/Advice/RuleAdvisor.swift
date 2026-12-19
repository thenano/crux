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

extension PlanAdvice {
    /// Keeps only edits about something the feedback mentions: a small model proposes valid but unrelated changes
    /// (seen: "block pulls feel stale" → longer sessions, strength first). Dropped ones count as rejected.
    public func relevant(to feedback: String, context: PlanContext) -> PlanAdvice {
        let text = feedback.lowercased()
        func says(_ words: [String]) -> Bool { words.contains { text.contains($0) } }
        func named(_ name: String) -> Bool {
            text.contains(name.components(separatedBy: "(")[0].trimmingCharacters(in: .whitespaces).lowercased())
        }
        func day(_ d: Weekday) -> Bool { text.contains(DayName.long(d).lowercased()) }
        let slot = { (id: Exercise.ID) in context.slots.first { $0.id == id } }
        let kept = edits.filter { edit in
            switch edit {
            case .minutes: says(["long", "short", "time", "min", "hour"])
            case .order: says(["first", "order", "before", "after"])
            case .days(let days): says(["days", "day off", "rest"]) || days.contains(where: day)
            case .place(let d, let name): day(d) || text.contains(name.lowercased())
            case .lacks(let item): text.contains(Equipment.label(item).lowercased())
            case .sets: says(["much", "easy", "hard", "volume", "sets", "tired", "more", "less"])
            case .remove(let id): slot(id).map { named($0.name) } ?? false
            case .swap(let id, let to):
                slot(id).map { named($0.name) || $0.alternatives.contains { $0.id == to && named($0.name) } } ?? false
            }
        }
        return PlanAdvice(edits: kept, rejected: rejected + edits.count - kept.count, unsupported: unsupported)
    }
}

/// Weekday names for matching what people type.
enum DayName {
    static func long(_ day: Weekday) -> String {
        ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][day.rawValue % 7]
    }
}
