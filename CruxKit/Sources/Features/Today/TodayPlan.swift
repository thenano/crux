import Domain
import Foundation

/// Today's session at a glance (design 2): one row per exercise, in run order, and roughly how long it takes.
public struct TodayPlan: Equatable, Sendable {
    /// Replaces a slot's exercise with its next alternative, for the rest of the plan.
    public struct Swap: Equatable, Sendable {
        public let slot: Exercise.ID
        public let to: Exercise.ID
    }

    /// A plan adjustment from a row, kept for the rest of the plan; removing is undone by restoring.
    public enum Change: Equatable, Sendable {
        case swap(Swap)
        case remove(slot: Exercise.ID)
        case restore(slot: Exercise.ID)
        /// The current place doesn't have this after all.
        case lacks(Equipment)
    }

    public struct Row: Equatable, Sendable {
        public var name: String
        public var dose: String
        public var load: String
        /// Runs inside another exercise's rest.
        public var inRest: Bool
        /// A researched demo video.
        public var video: URL? = nil
        public var swap: Swap? = nil
        /// The plan slot this row fills, to remove it.
        public var slot: Exercise.ID? = nil
        /// What this exercise uses here, beyond household items.
        public var needs: [Equipment] = []
    }

    public var title: String
    public var location: String
    public var minutes: Int
    public var rows: [Row]

    public init(
        title: String, location: String, steps: [Step], names: [Exercise.ID: String],
        media: [Exercise.ID: URL] = [:], swaps: [Exercise.ID: Swap] = [:],
        slots: [Exercise.ID: Exercise.ID] = [:], needs: [Exercise.ID: [Equipment]] = [:],
        timing: SessionTiming = SessionTiming()
    ) {
        self.title = title
        self.location = location
        var order: [Exercise.ID] = []
        var sets: [Exercise.ID: Set<Int>] = [:]
        var first: [Exercise.ID: Step] = [:]
        var seconds = Duration.zero
        for step in steps {
            if first[step.exerciseID] == nil {
                order.append(step.exerciseID)
                first[step.exerciseID] = step
            }
            sets[step.exerciseID, default: []].insert(step.set)
            if step.fills == nil { seconds += timing.work(step.dose) + (step.recovery ?? .zero) }
        }
        minutes = Int((seconds / .seconds(60)).rounded(.up))
        rows = order.map { id in
            let step = first[id]!
            return Row(
                name: names[id] ?? id, dose: "\(sets[id]!.count) × " + Self.describe(step.dose),
                load: step.load == .bodyweight ? "" : Format.describe(step.load), inRest: step.fills != nil,
                video: media[id], swap: swaps[id], slot: slots[id], needs: needs[id] ?? [])
        }
    }

    static func describe(_ dose: Dose) -> String {
        switch dose {
        case .reps(let n): "\(n)"
        case .time(let t): "\(Format.wholeSeconds(t))s"
        case .intervals(let reps, let on, let off):
            "\(reps) reps \(Format.wholeSeconds(on)):\(Format.wholeSeconds(off))"
        }
    }
}
