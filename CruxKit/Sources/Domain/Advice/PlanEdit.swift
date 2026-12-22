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
    /// A slot left out on some days, kept elsewhere.
    case removeOn(slot: Exercise.ID, Set<Weekday>)
    /// A slot swapped on some days only.
    case swapOn(slot: Exercise.ID, to: Exercise.ID, Set<Weekday>)

    /// A slot left out on these days only while it runs as this exercise; its other options stay.
    case removeAs(slot: Exercise.ID, Exercise.ID, Set<Weekday>)

    /// The same edit on every day.
    var everywhere: PlanEdit {
        switch self {
        case .removeOn(let slot, _): .remove(slot: slot)
        case .swapOn(let slot, let to, _): .swap(slot: slot, to: to)
        default: self
        }
    }

    /// Scoped edits one day each, so each day's change can be picked on its own; others as they are.
    public var perDay: [PlanEdit] {
        switch self {
        case .removeOn(let slot, let days): days.sorted().map { .removeOn(slot: slot, [$0]) }
        case .swapOn(let slot, let to, let days): days.sorted().map { .swapOn(slot: slot, to: to, [$0]) }
        default: [self]
        }
    }
}

/// A slot removed (`to` nil) or swapped on some days only. No session part: an exercise sits in one part only.
public struct DayEdit: Hashable, Codable, Sendable {
    public var slot: Exercise.ID
    public var to: Exercise.ID?
    public var days: Set<Weekday>
    /// Only where the slot runs as this exercise (a day's place picks among its options); nil for any.
    public var only: Exercise.ID?

    public init(slot: Exercise.ID, to: Exercise.ID? = nil, days: Set<Weekday>, only: Exercise.ID? = nil) {
        self.only = only
        self.slot = slot
        self.to = to
        self.days = days
    }

    /// `items` of a session on `day`: this slot left out or swapped on its days. A swap keeps the dose,
    /// so it only takes an exercise of the same mode.
    func apply(to items: [Prescription], on day: Weekday, library: [Exercise.ID: Exercise]) -> [Prescription] {
        items.compactMap { item in
            guard item.slot == slot, days.contains(day), only == nil || item.exerciseID == only else { return item }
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
        case .removeOn(let slot, let days): dayEdit(DayEdit(slot: slot, days: days))
        case .removeAs(let slot, let only, let days): dayEdit(DayEdit(slot: slot, days: days, only: only))
        case .swapOn(let slot, let to, let days): dayEdit(DayEdit(slot: slot, to: to, days: days))
        case .place(let day, let name):
            if let place = profile.locations.first(where: { $0.name == name }) {
                places[day] = place.id == locationID ? nil : place.id
            }
        }
    }

    /// Adds a day edit; one already on the same slot, days and exercise gives way.
    mutating func dayEdit(_ edit: DayEdit) {
        dayEdits.removeAll { $0.slot == edit.slot && $0.days == edit.days && $0.only == edit.only }
        dayEdits.append(edit)
    }
}
