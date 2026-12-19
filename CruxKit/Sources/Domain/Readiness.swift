import Foundation

/// The optional "how do you feel?" before a session. Weak lightens today's hard work by about a third (practitioner
/// guidance, Lattice); normal and strong leave the plan as is and are logged for patterns. How you feel predicts the
/// day better than group rules (Saw 2016, BJSM). See design/cycle-research.md.
public enum Readiness: String, CaseIterable, Codable, Sendable {
    case weak, normal, strong

    /// Today's items: on a weak day, two thirds of the sets (at least one) and one RPE lower, except rehab and
    /// mobility, which are dosed for the tissue, not the day.
    public func adjust(_ items: [Prescription], library: [Exercise.ID: Exercise]) -> [Prescription] {
        guard self == .weak else { return items }
        return items.map { item in
            guard let demand = library[item.exerciseID]?.demand, ![.rehab, .mobility].contains(demand) else {
                return item
            }
            var item = item
            item.sets = max(1, Int((Double(item.sets) * 2 / 3).rounded()))
            item.targetRPE = RPE(item.targetRPE.value - 1)
            return item
        }
    }
}
