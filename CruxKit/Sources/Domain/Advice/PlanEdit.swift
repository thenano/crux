import Foundation

/// A change the AI proposes. Untrusted: `PlanAdvice.decode` keeps only what `PlanContext` allows, and the user applies.
public enum PlanEdit: Hashable, Sendable {
    case remove(slot: Exercise.ID)
    case swap(slot: Exercise.ID, to: Exercise.ID)
    case minutes(Int)
    case days(Set<Weekday>)
    case order([SessionPart])
    case lacks(Equipment)
    /// Every such weekday trains at the named place.
    case place(Weekday, String)
    /// Sets added to (or taken from) every exercise outside rehab; absolute, within ±`VolumeRule.limit`.
    case sets(Int)
    /// A slot left out on some days (and one part of their sessions), kept elsewhere.
    case removeOn(slot: Exercise.ID, Scope)
    /// A slot swapped on some days only.
    case swapOn(slot: Exercise.ID, to: Exercise.ID, Scope)

    /// Scoped edits one day each, so each day's change can be picked on its own; others as they are.
    public var perDay: [PlanEdit] {
        switch self {
        case .removeOn(let slot, let scope): scope.single.map { .removeOn(slot: slot, $0) }
        case .swapOn(let slot, let to, let scope): scope.single.map { .swapOn(slot: slot, to: to, $0) }
        default: [self]
        }
    }
}

/// Where a scoped edit applies: these weekdays, and one part of their sessions (nil: all of it).
public struct Scope: Hashable, Codable, Sendable {
    public var days: Set<Weekday>
    public var part: SessionPart?

    public init(days: Set<Weekday>, part: SessionPart? = nil) {
        self.days = days
        self.part = part
    }

    /// One scope per day, in week order.
    var single: [Scope] { days.sorted().map { Scope(days: [$0], part: part) } }

    func covers(_ day: Weekday, _ part: SessionPart) -> Bool { days.contains(day) && (self.part ?? part) == part }
}

/// A slot removed (`to` nil) or swapped on some days only.
public struct DayEdit: Hashable, Codable, Sendable {
    public var slot: Exercise.ID
    public var to: Exercise.ID?
    public var scope: Scope

    public init(slot: Exercise.ID, to: Exercise.ID? = nil, scope: Scope) {
        self.slot = slot
        self.to = to
        self.scope = scope
    }

    /// `items` of a session on `day`: this slot left out or swapped where the scope covers it. A swap keeps the dose,
    /// so it only takes an exercise of the same mode.
    func apply(to items: [Prescription], on day: Weekday, library: [Exercise.ID: Exercise]) -> [Prescription] {
        items.compactMap { item in
            guard item.slot == slot, let part = library[item.exerciseID]?.part, scope.covers(day, part) else {
                return item
            }
            guard let to else { return nil }
            guard library[to]?.mode == item.dose.mode else { return item }
            var swapped = item
            swapped.exerciseID = to
            return swapped
        }
    }
}

extension Setup {
    /// Applies an edit that passed the gate.
    public mutating func apply(_ edit: PlanEdit) {
        switch edit {
        case .remove(let slot): removed.insert(slot)
        case .swap(let slot, let to): swaps[slot] = to
        case .minutes(let n): profile.minutesPerSession = n
        case .days(let days): profile.days = days
        case .order(let parts): order = parts
        case .lacks(let item): lacks(item)
        case .sets(let n): sets = n
        case .removeOn(let slot, let scope): dayEdit(DayEdit(slot: slot, scope: scope))
        case .swapOn(let slot, let to, let scope): dayEdit(DayEdit(slot: slot, to: to, scope: scope))
        case .place(let day, let name):
            if let place = profile.locations.first(where: { $0.name == name }) {
                places[day] = place.id == locationID ? nil : place.id
            }
        }
    }

    /// Adds a day edit; one already on the same slot, days and part gives way.
    mutating func dayEdit(_ edit: DayEdit) {
        dayEdits.removeAll { $0.slot == edit.slot && $0.scope == edit.scope }
        dayEdits.append(edit)
    }
}
