import Foundation

/// Puts one plan week's work on its days. Each day runs what its place can: an item swaps to its first alternative
/// that place can run, else it's left out (`missing`). Crag days only warm up (`CragDay`), so they aren't checked.
struct Placement {
    let library: [Exercise.ID: Exercise]
    let timing: SessionTiming
    let limit: Duration
    let crag: Set<Weekday>
    /// Equipment each day's place has; a day not listed runs anything.
    let places: [Weekday: Set<Equipment>]
    private(set) var missing: [(Program.ID, [Prescription])] = []

    init(
        library: [Exercise.ID: Exercise], timing: SessionTiming, limit: Duration, crag: Set<Weekday>,
        places: [Weekday: Set<Equipment>]
    ) {
        self.library = library
        self.timing = timing
        self.limit = limit
        self.crag = crag
        self.places = places
    }

    /// `items` as `day`'s place runs them.
    func runnable(_ items: [Prescription], on day: Weekday) -> (kept: [Prescription], missing: [Prescription]) {
        guard let available = places[day], !crag.contains(day) else { return (items, []) }
        var kept: [Prescription] = []
        var missing: [Prescription] = []
        for item in items {
            let option = ([item.exerciseID] + item.alternatives).first {
                library[$0]?.variant(with: available) != nil
            }
            guard let option else {
                missing.append(item)
                continue
            }
            var swapped = item
            swapped.exerciseID = option
            kept.append(swapped)
        }
        return (kept, missing)
    }

    /// `items` on `day`, noting what its place can't run as `program`'s.
    mutating func adding(_ items: [Prescription], of program: Program.ID, to day: [Prescription], on weekday: Weekday)
        -> [Prescription]
    {
        let (kept, left) = runnable(items, on: weekday)
        if !left.isEmpty { missing.append((program, left)) }
        var seen = Set(day.map(\.exerciseID))
        return day + kept.filter { seen.insert($0.exerciseID).inserted }
    }

    /// The lead's sessions spread over `days`, off crag days when enough others are free; the rest, in priority order,
    /// join a session with room, else take a free day, else come back unplaced, crag days last. Accessories go last as
    /// add-ons (`addOns`). A crag day only warms up (`CragDay`), so hard work goes elsewhere when the week allows; a
    /// crag day left empty still gets the lead's session to warm up from. Empty days are left out.
    mutating func place(
        _ allotted: [Planner.ProgramWeek], lead: Program.ID, leadSessions: Int, days: [Weekday]
    ) -> (sessions: [(Weekday, [Prescription])], unplaced: [(Program.ID, [Prescription])]) {
        let off = days.filter { !crag.contains($0) }
        let outside = days.filter { crag.contains($0) }
        let leadItems = allotted.first { $0.id == lead }!.spec.items
        var sessions: [Weekday: [Prescription]] = [:]
        let leadDays =
            off.count >= leadSessions
            ? Planner.spread(leadSessions, over: off) : off + Planner.spread(leadSessions - off.count, over: outside)
        for day in leadDays { sessions[day] = adding(leadItems, of: lead, to: [], on: day) }
        var unplaced: [(Program.ID, [Prescription])] = []
        let others = allotted.filter { $0.id != lead && !$0.spec.items.isEmpty }
        for week in others where week.role != .accessory {
            let spec = week.spec
            var candidates = Planner.spread(spec.sessions, over: off)
            candidates += (off + outside).filter { !candidates.contains($0) }
            var placed = 0
            for day in candidates where placed < spec.sessions {
                let current = sessions[day, default: []]
                // Care always lands, over the session length if need be.
                guard week.role.isHealth || length(of: current + runnable(spec.items, on: day).kept) <= limit
                else { continue }
                sessions[day] = adding(spec.items, of: week.id, to: current, on: day)
                placed += 1
            }
            unplaced += Array(repeating: (week.id, spec.items), count: spec.sessions - placed)
        }
        unplaced += addOns(others.filter { $0.role == .accessory }, into: &sessions, days: off + outside)
        climbEveryWallDay(off, from: allotted, into: &sessions)
        for day in outside where sessions[day] == nil && !leadItems.isEmpty { sessions[day] = leadItems }
        return (
            sessions.keys.sorted().compactMap { day in sessions[day]!.isEmpty ? nil : (day, sessions[day]!) }, unplaced
        )
    }

    /// A training day at a place with a wall or board always climbs: one with no climbing gets the week's first
    /// climbing item that runs there, over the session length if need be.
    func climbEveryWallDay(
        _ days: [Weekday], from allotted: [Planner.ProgramWeek], into sessions: inout [Weekday: [Prescription]]
    ) {
        let climbing = allotted.flatMap(\.spec.items).filter { library[$0.exerciseID]?.part == .climbing }
        for day in days {
            guard let available = places[day], let today = sessions[day],
                !available.isDisjoint(with: Equipment.climbing),
                !today.contains(where: { library[$0.exerciseID]?.part == .climbing }),
                let climb = runnable(climbing, on: day).kept.first
            else { continue }
            sessions[day] = today + [climb]
        }
    }

    /// Accessories (base strength, mobility) go in one item at a time, taking turns across Programs so each area gets
    /// some, into the sessions with the most room, up to their sessions a week. What finds no room then fills one free
    /// day as its own session. Items placed fewer times than asked come back per Program.
    mutating func addOns(
        _ weeks: [Planner.ProgramWeek], into sessions: inout [Weekday: [Prescription]], days: [Weekday]
    ) -> [(Program.ID, [Prescription])] {
        let longest = weeks.map(\.spec.items.count).max() ?? 0
        let turns = (0..<longest).flatMap { k in weeks.filter { k < $0.spec.items.count }.map { ($0, $0.spec.items[k]) }
        }
        // Crag days only warm up, so add-ons there would never run.
        let trained = sessions.keys.sorted().filter { !crag.contains($0) }
        let free = days.first { sessions[$0] == nil && !crag.contains($0) }
        var short: [Program.ID: [Prescription]] = [:]
        var left: [(Planner.ProgramWeek, Prescription)] = []
        for (week, item) in turns {
            let roomiest = trained.sorted { length(of: sessions[$0]!) < length(of: sessions[$1]!) }
            var placed = 0
            for day in roomiest where placed < week.spec.sessions {
                guard let fit = runnable([item], on: day).kept.first,
                    !sessions[day]!.contains(where: { $0.exerciseID == fit.exerciseID }),
                    length(of: sessions[day]! + [fit]) <= limit
                else { continue }
                sessions[day]!.append(fit)
                placed += 1
            }
            if placed == 0 {
                left.append((week, item))
            } else if placed < week.spec.sessions {
                short[week.id, default: []].append(item)
            }
        }
        for (week, item) in left {
            if let free, let fit = runnable([item], on: free).kept.first,
                length(of: sessions[free, default: []] + [fit]) <= limit
            {
                sessions[free, default: []].append(fit)
                if week.spec.sessions == 1 { continue }
            }
            short[week.id, default: []].append(item)
        }
        return weeks.compactMap { w in short[w.id].map { (w.id, $0) } }
    }

    func length(of items: [Prescription]) -> Duration {
        items.reduce(Duration.zero) { $0 + timing.length(of: $1, exercise: library[$1.exerciseID]) }
    }
}
