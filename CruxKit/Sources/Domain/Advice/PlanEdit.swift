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
        case .place(let day, let name):
            if let place = profile.locations.first(where: { $0.name == name }) {
                places[day] = place.id == locationID ? nil : place.id
            }
        }
    }
}
