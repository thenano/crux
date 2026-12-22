import Foundation

/// Puts one plan week's work on its days. Each day runs what its place can: an item swaps to its first alternative
/// that place can run, else it's left out (`missing`). Crag days only warm up (`CragDay`), so they aren't checked.
/// Light days take only `isLight` work, at their own length.
struct Placement {
    let library: [Exercise.ID: Exercise]
    let timing: SessionTiming
    let minutes: Int
    let crag: Set<Weekday>
    let light: Set<Weekday>
    let lightMinutes: Int
    /// Equipment each day's place has; a day not listed runs anything.
    let places: [Weekday: Set<Equipment>]
    private(set) var missing: [(Program.ID, Weekday, [Prescription])] = []

    init(
        library: [Exercise.ID: Exercise], timing: SessionTiming, minutes: Int, crag: Set<Weekday>,
        places: [Weekday: Set<Equipment>], light: Set<Weekday> = [], lightMinutes: Int = Profile.defaultLightMinutes
    ) {
        self.library = library
        self.timing = timing
        self.minutes = minutes
        self.crag = crag
        self.places = places
        self.light = light
        self.lightMinutes = lightMinutes
    }

    func limit(_ day: Weekday) -> Duration { .seconds((light.contains(day) ? lightMinutes : minutes) * 60) }

    /// Fits a light day: care, or neither climbing nor finger work.
    func isLight(_ item: Prescription) -> Bool {
        item.care || library[item.exerciseID].map { $0.part != .climbing && !$0.regions.contains(.fingers) } ?? true
    }

    /// `items` as `day`'s place runs them.
    func runnable(_ items: [Prescription], on day: Weekday) -> (kept: [Prescription], missing: [Prescription]) {
        guard let available = places[day], !crag.contains(day) else { return (items, []) }
        var kept: [Prescription] = []
        var missing: [Prescription] = []
        for item in items {
            let option = options(item).first { library[$0]?.variant(with: available) != nil }
            guard let option else {
                missing.append(item)
                continue
            }
            var swapped = item
            swapped.run(as: option)
            kept.append(swapped)
        }
        return (kept, missing)
    }

    /// Every item (or an alternative) runs with `day`'s kit; a day not listed runs anything.
    func portable(_ items: [Prescription], on day: Weekday) -> Bool {
        guard let available = places[day] else { return true }
        return items.allSatisfy { item in
            options(item).contains { library[$0]?.variant(with: available) != nil }
        }
    }

    /// What `item` can run as at its dose: itself, or an alternative done the same way (reps or timed).
    func options(_ item: Prescription) -> [Exercise.ID] {
        [item.exerciseID] + item.alternatives.filter { library[$0]?.mode == item.dose.mode }
    }

    /// `items` on `day`, noting what its place can't run as `program`'s.
    mutating func adding(_ items: [Prescription], of program: Program.ID, to day: [Prescription], on weekday: Weekday)
        -> [Prescription]
    {
        let (kept, left) = runnable(items, on: weekday)
        if !left.isEmpty { missing.append((program, weekday, left)) }
        var seen = Set(day.map(\.exerciseID))
        return day + kept.filter { seen.insert($0.exerciseID).inserted }
    }

    /// The lead's sessions spread over `days`; the rest, in priority order, join a session with room, else take a free
    /// day, else come back unplaced. Accessories go last as add-ons (`addOns`). A crag day runs its own warm-up
    /// (`CragDay`), so it takes only care work its kit runs; work with no other day comes back unplaced, never lost
    /// on a crag. Empty days are left out, crag days excepted.
    mutating func place(
        _ allotted: [Planner.ProgramWeek], lead: Program.ID, leadSessions: Int, days: [Weekday]
    ) -> (sessions: [(Weekday, [Prescription])], unplaced: [(Program.ID, [Prescription], Tradeoff.Reason)]) {
        let off = days.filter { !crag.contains($0) }
        let full = off.filter { !light.contains($0) }
        let easy = off.filter(light.contains)
        let outside = days.filter { crag.contains($0) }
        let leadItems = allotted.first { $0.id == lead }!.spec.items
        var sessions: [Weekday: [Prescription]] = [:]
        let leadDays =
            full.count >= leadSessions
            ? Planner.spread(leadSessions, over: full)
            : full + Planner.spread(leadSessions - full.count, over: easy)
        for day in leadDays { sessions[day] = adding(leadItems, of: lead, to: [], on: day) }
        var unplaced = Array(repeating: (lead, leadItems, Tradeoff.Reason.days), count: leadSessions - leadDays.count)
        let others = allotted.filter { $0.id != lead && !$0.spec.items.isEmpty }
        for week in others where week.role != .accessory {
            let spec = week.spec
            // Care goes anywhere; light work tries light days first; the rest stays off them.
            let first = week.role.isHealth ? off : spec.items.allSatisfy(isLight) ? easy + full : full
            var candidates = Planner.spread(spec.sessions, over: first)
            // Care goes to a crag day only when the crag's kit runs it.
            let crags = week.role.isHealth ? outside.filter { portable(spec.items, on: $0) } : []
            candidates += (first + crags).filter { !candidates.contains($0) }
            var placed = 0
            var full = false
            for day in candidates where placed < spec.sessions {
                let current = sessions[day, default: []]
                // Care always lands, over the session length if need be.
                guard week.role.isHealth || length(of: current + runnable(spec.items, on: day).kept) <= limit(day)
                else {
                    full = true
                    continue
                }
                sessions[day] = adding(spec.items, of: week.id, to: current, on: day)
                placed += 1
            }
            unplaced += Array(repeating: (week.id, spec.items, full ? .time : .days), count: spec.sessions - placed)
        }
        unplaced += addOns(others.filter { $0.role == .accessory }, into: &sessions, days: off).map {
            ($0.0, $0.1, .time)
        }
        climbEveryWallDay(full, from: allotted, into: &sessions)
        for day in outside where sessions[day] == nil && !leadItems.isEmpty { sessions[day] = [] }
        return (
            sessions.keys.sorted().compactMap { day in
                sessions[day]!.isEmpty && !crag.contains(day) ? nil : (day, sessions[day]!)
            }, unplaced
        )
    }

    /// A training day at a place with a wall or board always climbs: one with no climbing gets the week's first
    /// climbing item that runs there, over the session length if need be.
    func climbEveryWallDay(
        _ days: [Weekday], from allotted: [Planner.ProgramWeek], into sessions: inout [Weekday: [Prescription]]
    ) {
        let climbing = allotted.flatMap(\.spec.items).filter { library[$0.exerciseID]?.part == .climbing }
        for day in days where atWall(day) && !climbs(sessions[day]) {
            if let climb = runnable(climbing, on: day).kept.first { sessions[day]!.append(climb) }
        }
    }

    func atWall(_ day: Weekday) -> Bool { places[day].map { !$0.isDisjoint(with: Equipment.climbing) } ?? false }

    /// No session (nothing to add to) counts as climbing.
    func climbs(_ session: [Prescription]?) -> Bool {
        session.map { $0.contains { library[$0.exerciseID]?.part == .climbing } } ?? true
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
        let free = days.filter { sessions[$0] == nil && !crag.contains($0) }
        var short: [Program.ID: [Prescription]] = [:]
        var left: [(Planner.ProgramWeek, Prescription)] = []
        for (week, item) in turns {
            let byRoom = trained.sorted { length(of: sessions[$0]!) < length(of: sessions[$1]!) }
            let roomiest =
                isLight(item)
                ? byRoom.filter(light.contains) + byRoom.filter { !light.contains($0) }
                : byRoom.filter { !light.contains($0) }
            var placed = 0
            for day in roomiest where placed < week.spec.sessions {
                guard let fit = runnable([item], on: day).kept.first,
                    !sessions[day]!.contains(where: { $0.exerciseID == fit.exerciseID }),
                    length(of: sessions[day]! + [fit]) <= limit(day)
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
            if let free = free.first(where: { isLight(item) || !light.contains($0) }),
                let fit = runnable([item], on: free).kept.first,
                length(of: sessions[free, default: []] + [fit]) <= limit(free)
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
