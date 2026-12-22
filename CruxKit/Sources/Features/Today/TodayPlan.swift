import Domain
import Foundation

/// Today's session at a glance (design 2): one row per exercise, in run order, and roughly how long it takes.
public struct TodayPlan: Equatable, Sendable {
    /// Replaces a slot's exercise with its next alternative, for the rest of the plan.
    public struct Swap: Equatable, Sendable {
        public let slot: Exercise.ID
        public let to: Exercise.ID
        /// What the swap brings in, for the menu.
        public var name = ""

        public init(slot: Exercise.ID, to: Exercise.ID, name: String = "") {
            self.slot = slot
            self.to = to
            self.name = name
        }
    }

    /// A plan adjustment from a row, kept for the rest of the plan; removing is undone by restoring.
    public enum Change: Equatable, Sendable {
        case swap(Swap)
        case remove(slot: Exercise.ID)
        case restore(slot: Exercise.ID)
        /// Takes back a removal or swap made for some days only.
        case restoreDay(DayEdit)
        /// The current place doesn't have this after all.
        case lacks(Equipment, at: Location.ID?)
        /// Train this session somewhere else, this time only.
        case placeOnce(Session.ID, Location.ID)
        /// Train every such weekday at a place; nil follows the main place.
        case placeEvery(Weekday, Location.ID?)
        /// Every day without its own place trains here: travelling, say.
        case placeMain(Location.ID)
        /// A session over the user's length is kept whole or trimmed.
        case fit(Session.ID, Fit)
    }

    /// What a row trains, for its colour: lifts and fingers, prehab and mobility, or climbing.
    public enum Kind: Equatable, Sendable {
        case strength, care, climbing

        var part: SessionPart { self == .climbing ? .climbing : .strength }
    }

    /// A session part with its own minutes; strength and climbing never mix.
    public struct Part: Equatable, Sendable {
        public let part: SessionPart
        public let minutes: Int
        public let rows: [Row]
    }

    public struct Row: Equatable, Sendable {
        public var name: String
        public var dose: String
        public var load: String
        /// Runs inside another exercise's rest.
        public var inRest: Bool
        /// A researched demo video.
        public var video: URL? = nil
        /// Every exercise this slot could swap to here.
        public var swaps: [Swap] = []
        /// The plan slot this row fills, to remove it.
        public var slot: Exercise.ID? = nil
        /// What this exercise uses here, beyond household items.
        public var needs: [Equipment] = []
        public var kind: Kind = .strength
        /// How to do it, when the name and dose don't say: a crag day's focus.
        public var detail = ""
        /// Form cues, shown in the exercise sheet.
        public var cues: [String] = []
    }

    public var title: String
    public var location: String
    public var minutes: Int
    public var rows: [Row]
    public var parts: [Part]
    /// Set by the model: the session, the user's length, and the fit chosen when it runs over.
    public var session: Session.ID? = nil
    /// Where it's built for.
    public var place: Location.ID? = nil
    /// A crag day: these rows are the warm-up, then open-ended climbing outside.
    public private(set) var outside = false
    /// Logged: shown as it was done, not open to plan changes.
    public private(set) var done = false

    /// Turns the plan into a crag day's: the warm-up, then climbing outside with no set length, for the block's focus.
    public mutating func climbOutside(_ focus: (title: String, detail: String) = ("Climb outside", "")) {
        outside = true
        title = focus.title
        parts.append(
            Part(
                part: .climbing, minutes: 0,
                rows: [
                    Row(
                        name: focus.title, dose: "open", load: "", inRest: false, kind: .climbing,
                        detail: focus.detail)
                ]))
    }
    public var limit: Int? = nil
    public var fit: Fit? = nil

    /// Minutes over the user's length, before any trim; nil when it fits or was kept whole.
    public var over: Int? = nil

    public init(
        title: String, location: String, steps: [Step], names: [Exercise.ID: String],
        media: [Exercise.ID: URL] = [:], cues: [Exercise.ID: [String]] = [:], swaps: [Exercise.ID: [Swap]] = [:],
        slots: [Exercise.ID: Exercise.ID] = [:], needs: [Exercise.ID: [Equipment]] = [:],
        order plan: [Exercise.ID] = [], kinds: [Exercise.ID: Kind] = [:], timing: SessionTiming = SessionTiming()
    ) {
        self.title = title
        self.location = location
        var order: [Exercise.ID] = []
        var sets: [Exercise.ID: Set<Int>] = [:]
        var first: [Exercise.ID: Step] = [:]
        let part = { (id: Exercise.ID) in (kinds[id] ?? .strength).part }
        for step in steps {
            if first[step.exerciseID] == nil {
                order.append(step.exerciseID)
                first[step.exerciseID] = step
            }
            sets[step.exerciseID, default: []].insert(step.set)
        }
        // Fillers run inside a rest, so only main sets and their rests take time.
        let seconds = { (p: SessionPart?) in
            steps.filter { $0.fills == nil && (p == nil || part($0.exerciseID) == p) }
                .reduce(Duration.zero) { $0 + timing.work($1.dose) + ($1.recovery ?? .zero) }
        }
        let mins = { (d: Duration) in Int((d / .seconds(60)).rounded(.up)) }
        minutes = mins(seconds(nil))
        // Parts in the order they run; rows within a part in plan order, so a swap keeps its place.
        let parts = order.map(part).uniqued()
        let rank = { (id: Exercise.ID) in plan.firstIndex(of: id) ?? plan.count + order.firstIndex(of: id)! }
        order = parts.flatMap { p in order.filter { part($0) == p }.sorted { rank($0) < rank($1) } }
        rows = order.map { id in
            let step = first[id]!
            return Row(
                name: names[id] ?? id, dose: Self.describe(step.dose, times: sets[id]!.count),
                load: Self.describe(step.load), inRest: step.fills != nil,
                video: media[id], swaps: swaps[id] ?? [], slot: slots[id],
                needs: needs[id] ?? [], kind: kinds[id] ?? .strength, cues: cues[id] ?? []
            )
        }
        self.parts = Self.parts(rows) { mins(seconds($0)) }
    }

    /// A done session as logged: what was actually done, where, and how long, whatever the plan says now.
    public init(logged log: SessionLog, names: [Exercise.ID: String], kinds: [Exercise.ID: Kind]) {
        title = "Done"
        done = true
        location = log.place ?? ""
        minutes = log.minutes ?? 0
        session = log.sessionID
        // One set per round: a right side follows its left.
        let sets = log.sets.filter { !$0.skipped && $0.side != .right }
        rows = sets.map(\.exerciseID).uniqued().map { id in
            let done = sets.filter { $0.exerciseID == id }
            return Row(
                name: names[id] ?? id, dose: Self.describe(done[0].dose, times: done.count),
                load: Self.describe(done[0].load), inRest: false, kind: kinds[id] ?? .strength)
        }
        parts = Self.parts(rows) { _ in 0 }
    }

    /// Rows grouped into their parts, in the order the parts first appear.
    static func parts(_ rows: [Row], minutes: (SessionPart) -> Int) -> [Part] {
        rows.map(\.kind.part).uniqued().map { p in
            Part(part: p, minutes: minutes(p), rows: rows.filter { $0.kind.part == p })
        }
    }

    /// "3 × 10s".
    static func describe(_ dose: Dose, times: Int) -> String { "\(times) × " + describe(dose) }

    /// Blank for bodyweight.
    static func describe(_ load: Load) -> String { load == .bodyweight ? "" : Format.describe(load) }

    static func describe(_ dose: Dose) -> String {
        switch dose {
        case .reps(let n): "\(n)"
        case .time(let t): "\(Format.wholeSeconds(t))s"
        case .intervals(let reps, let on, let off):
            "\(reps) reps \(Format.wholeSeconds(on)):\(Format.wholeSeconds(off))"
        }
    }
}
