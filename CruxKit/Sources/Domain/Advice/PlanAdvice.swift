import Foundation

/// What the AI may change: the plan's slots outside rehab, with their alternatives; lengths; the place's equipment.
public struct PlanContext: Sendable {
    public struct Slot: Sendable {
        public let id: Exercise.ID
        public let name: String
        public let alternatives: [(id: Exercise.ID, name: String)]
        /// What it runs each day of the shown week: a day's place can run another of its options.
        public let shown: [Weekday: (id: Exercise.ID, name: String)]

        public init(
            id: Exercise.ID, name: String, alternatives: [(id: Exercise.ID, name: String)],
            shown: [Weekday: (id: Exercise.ID, name: String)] = [:]
        ) {
            self.id = id
            self.name = name
            self.alternatives = alternatives
            self.shown = shown
        }

        /// Its name on `day`, else in general.
        public func name(on day: Weekday?) -> String { day.flatMap { shown[$0]?.name } ?? name }

        /// Every name the user may know it by.
        var names: [String] { [name] + shown.values.map(\.name) }

        /// "; shown as Brisk walk on 2": the days it goes by another name.
        var renamed: String {
            shown.filter { $0.value.name != name }.sorted { $0.key < $1.key }
                .map { "; shown as \($0.value.name) on \($0.key.rawValue)" }.joined()
        }
    }

    public let slots: [Slot]
    public let minuteChoices: [Int]
    public let minutes: Int
    public let days: Set<Weekday>
    public let order: [SessionPart]
    public let place: String
    public let equipment: Set<Equipment>
    /// Days and lengths: "Tue: 105 min".
    public let week: [String]
    /// The user's places by name, and where each training day goes.
    public let places: [String]
    public let dayPlaces: [Weekday: String]
    /// What this week's block trains.
    public let block: PhaseType?
    /// Sets added to every exercise outside rehab now.
    public let sets: Int
    /// Each training day's slots by part, shareable ones only: "Sat (crag: warm-up only) strength: a, b".
    public let sessions: [String]

    public init(
        slots: [Slot], minuteChoices: [Int], minutes: Int, days: Set<Weekday>, order: [SessionPart], place: String,
        equipment: Set<Equipment>, week: [String], places: [String] = [], dayPlaces: [Weekday: String] = [:],
        block: PhaseType? = nil, sets: Int = 0, sessions: [String] = []
    ) {
        self.sessions = sessions
        self.sets = sets
        self.block = block
        self.places = places
        self.dayPlaces = dayPlaces
        self.slots = slots
        self.minuteChoices = minuteChoices
        self.minutes = minutes
        self.days = days
        self.order = order
        self.place = place
        self.equipment = equipment
        self.week = week
    }

    /// The safety gate: an edit survives only if it names what the user could pick by hand.
    /// The allowed edits, each once, in order.
    public func gate(_ edits: [PlanEdit]) -> [PlanEdit] {
        edits.filter(allows).uniqued()
    }

    public func allows(_ edit: PlanEdit) -> Bool {
        switch edit {
        case .remove(let slot), .removeAs(let slot, _, _): slots.contains { $0.id == slot }
        case .swap(let slot, let to): slots.first { $0.id == slot }?.alternatives.contains { $0.id == to } == true
        case .minutes(let n): minuteChoices.contains(n)
        case .days(let days): !days.isEmpty
        case .order(let parts): Set(parts) == Set(SessionPart.allCases) && parts.count == SessionPart.allCases.count
        case .lacks(let item): equipment.contains(item)
        case .place(let day, let name): days.contains(day) && places.contains(name)
        case .sets(let n): (-VolumeRule.limit...VolumeRule.limit).contains(n)
        case .removeOn(let slot, let some): allows(.remove(slot: slot)) && fits(some)
        case .swapOn(let slot, let to, let some): allows(.swap(slot: slot, to: to)) && fits(some)
        }
    }

    /// Some of the training days, none other.
    func fits(_ some: Set<Weekday>) -> Bool { !some.isEmpty && some.isSubset(of: days) }
}

/// The AI's reply: edits that passed the gate, how many didn't, and asks the app can't do yet.
public struct PlanAdvice: Equatable, Sendable {
    public static let maxEdits = 10
    public static let maxCharacters = 20_000
    /// Longest feedback read; the rest is dropped.
    public static let maxFeedback = 2_000
    /// Notes kept from "unsupported", and their length.
    static let maxNotes = 5
    static let maxNoteLength = 200

    public let edits: [PlanEdit]
    public let rejected: Int
    public let unsupported: [String]

    struct Raw: Decodable {
        struct Edit: Decodable {
            let op: String
            let slot: String?
            let to: String?
            let minutes: Int?
            let days: [Int]?
            let order: [String]?
            let equipment: String?
            let day: Int?
            let place: String?
            let sets: Int?
            /// Scope of a remove or swap: ISO weekdays.
            let on: [Int]?
        }
        /// One malformed edit counts as rejected; the others stand.
        struct Lossy: Decodable {
            let edit: Edit?
            init(from decoder: any Decoder) throws { edit = try? Edit(from: decoder) }
        }
        let edits: [Lossy]
        let unsupported: [String]?
    }

    public enum Failure: Error, Equatable {
        case tooLong, unreadable
    }

    /// Decodes a pasted reply (code fences and chatter ignored) and keeps what `context` allows.
    public static func decode(_ text: String, context: PlanContext) throws(Failure) -> PlanAdvice {
        guard text.count <= maxCharacters else { throw .tooLong }
        guard let json = text.outermostJSONObject, let raw = try? JSONDecoder().decode(Raw.self, from: Data(json.utf8))
        else { throw .unreadable }
        let parsed = raw.edits.prefix(maxEdits).map { $0.edit.flatMap(edit) }
        let kept = context.gate(parsed.compactMap(\.self))
        // A small model can echo the prompt's "<…>" placeholder as a note.
        let notes = (raw.unsupported ?? []).filter { !($0.hasPrefix("<") && $0.hasSuffix(">")) }.prefix(maxNotes).map {
            String($0.prefix(maxNoteLength))
        }
        return PlanAdvice(edits: kept, rejected: raw.edits.count - kept.count, unsupported: notes)
    }

    static func edit(_ e: Raw.Edit) -> PlanEdit? {
        let on = e.on.map { Set($0.compactMap(Weekday.init(rawValue:))) }
        switch (e.op, on) {
        case ("remove", let days?): return e.slot.map { .removeOn(slot: $0, days) }
        case ("swap", let days?): return e.slot.flatMap { slot in e.to.map { .swapOn(slot: slot, to: $0, days) } }
        default: break
        }
        return switch e.op {
        case "remove": e.slot.map { .remove(slot: $0) }
        case "swap": e.slot.flatMap { slot in e.to.map { .swap(slot: slot, to: $0) } }
        case "minutes": e.minutes.map(PlanEdit.minutes)
        case "days": e.days.map { Set($0.compactMap(Weekday.init(rawValue:))) }.map(PlanEdit.days)
        case "order": e.order.map { .order($0.compactMap(SessionPart.init)) }
        case "lacks": e.equipment.map { .lacks(Equipment($0)) }
        case "place": e.day.flatMap(Weekday.init(rawValue:)).flatMap { day in e.place.map { .place(day, $0) } }
        case "sets": e.sets.map(PlanEdit.sets)
        default: nil
        }
    }

    /// Nothing to change.
    public static let none = PlanAdvice(edits: [], rejected: 0, unsupported: [])

    public init(edits: [PlanEdit], rejected: Int, unsupported: [String]) {
        self.edits = edits
        self.rejected = rejected
        self.unsupported = unsupported
    }

    /// The plan in brief and the only edits the app accepts, then the user's words.
    public static func prompt(feedback: String, context: PlanContext) -> String {
        brief(context) + "\n\n" + words(feedback)
    }

    /// The user's words, last, so everything before them can be cached.
    public static func words(_ feedback: String) -> String { "Athlete's feedback:\n\(feedback.prefix(maxFeedback))" }

    /// The part of the prompt that stays the same for a plan.
    public static func brief(_ context: PlanContext) -> String {
        let slots = context.slots.map { slot in
            "- \(slot.id): \(slot.name)\(slot.renamed)"
                + (slot.alternatives.isEmpty
                    ? "" : "; swaps: " + slot.alternatives.map { "\($0.id) (\($0.name))" }.joined(separator: ", "))
        }
        let days = context.days.sorted().map { String($0.rawValue) }.joined(separator: ", ")
        return """
            You adjust a climbing training plan. The athlete says what's off; reply with edits the app can apply.

            This week\(context.block.map { " (a \($0.title) block)" } ?? ""):
            \(context.week.joined(separator: "\n"))

            Settings: \(context.minutes) min per session (choices: \(context.minuteChoices.map(String.init).joined(separator: ", "))); \
            training days (ISO, Monday = 1): \(days); parts run \(context.order.map(\.rawValue).joined(separator: " then ")); \
            place: \(context.place), with \(context.equipment.sorted().map(\.id).joined(separator: ", ")); \
            sets added to every non-rehab exercise: \(context.sets) (\(-VolumeRule.limit) to \(VolumeRule.limit)).
            Places: \(context.places.joined(separator: ", ")); by day: \(
                context.dayPlaces.sorted { $0.key < $1.key }.map { "\($0.key.rawValue): \($0.value)" }
                    .joined(separator: ", ")). Crag days are a warm-up, then climbing outside.

            Exercises by slot (pain work is listed only when the athlete chose to include it):
            \(slots.joined(separator: "\n"))

            Each training day's slots, by part:
            \(context.sessions.joined(separator: "\n"))

            Reply with only a JSON object:
            {"edits": [{"op": "remove", "slot": "<slot>"} | {"op": "swap", "slot": "<slot>", "to": "<one of its swaps>"} \
            | either of those two with "on": [<1-7>], to change only those days (not crag days: their warm-up is fixed) \
            | {"op": "minutes", "minutes": <a choice>} | {"op": "days", "days": [<1-7>]} \
            | {"op": "order", "order": ["strength", "climbing"] or ["climbing", "strength"]} \
            | {"op": "lacks", "equipment": "<item the place has>"} | {"op": "place", "day": <a training day>, "place": "<a place>"} \
            | {"op": "sets", "sets": <\(-VolumeRule.limit) to \(VolumeRule.limit)>}], \
            "unsupported": ["<anything asked that these edits can't do>"]}
            Use only the ids above. Only make edits that answer the feedback; none is fine. Keep edits few. \
            When the athlete names days or a kind of session (e.g. crag days, warm-ups), scope edits to it \
            with "on" instead of changing every session. \
            Put anything else in "unsupported".
            """
    }
}

extension PlanAdvice {
    /// Feedback as matched: lowercased, curly apostrophes straightened.
    static func plain(_ feedback: String) -> String {
        feedback.lowercased().replacingOccurrences(of: "’", with: "'")
    }

    /// Whether `name` (before any bracket) is in the matched `text`.
    static func names(_ name: String, in text: String) -> Bool {
        text.contains(name.components(separatedBy: "(")[0].trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// The words name some days or a kind of session: a day, the weekend, a place, crag or a warm-up. Assumption:
    /// these words, from the feedback that went wrong ("crag warmups are too long").
    static func namesSessions(_ text: String, context: PlanContext) -> Bool {
        let kinds =
            ["weekend", "crag", "outdoor", "warm-up", "warmup", "warm up"] + context.places.map { $0.lowercased() }
        return Weekday.allCases.contains { text.contains($0.name.lowercased()) } || kinds.contains { text.contains($0) }
    }

    /// Feedback for Claude, not the phone: it names days or a kind of session but no exercise, so what to change
    /// there is a judgement the small model gets wrong (seen: shorter sessions everywhere, made-up slot ids).
    public static func needsJudgement(_ feedback: String, context: PlanContext) -> Bool {
        let text = plain(feedback)
        let exercises = context.slots.flatMap { $0.names + $0.alternatives.map(\.name) }
        return namesSessions(text, context: context) && !exercises.contains { names($0, in: text) }
    }

    /// Keeps only edits about something the feedback mentions: a small model proposes valid but unrelated changes
    /// (seen: "block pulls feel stale" → longer sessions, strength first). Words about some sessions keep whole-plan
    /// edits out; words about none make day edits whole-plan (seen: "I don't like ring rows" → made-up days). Dropped
    /// ones count as rejected.
    public func relevant(to feedback: String, context: PlanContext) -> PlanAdvice {
        let text = Self.plain(feedback)
        let whole = !Self.namesSessions(text, context: context)
        func says(_ words: [String]) -> Bool { words.contains { text.contains($0) } }
        func named(_ name: String) -> Bool { Self.names(name, in: text) }
        func named(_ slot: PlanContext.Slot) -> Bool { slot.names.contains(where: named) }
        func day(_ d: Weekday) -> Bool { text.contains(d.name.lowercased()) }
        let slot = { (id: Exercise.ID) in context.slots.first { $0.id == id } }
        let kept = edits.map { whole ? $0.everywhere : $0 }.filter { edit in
            switch edit {
            case .minutes: whole && says(["long", "short", "time", "min", "hour"])
            case .order: whole && says(["first", "order", "before", "after"])
            case .days(let days): says(["days", "day off", "rest"]) || days.contains(where: day)
            case .place(let d, let name): day(d) || text.contains(name.lowercased())
            case .lacks(let item): text.contains(Equipment.label(item).lowercased())
            case .sets: whole && says(["much", "easy", "hard", "volume", "sets", "tired", "more", "less"])
            case .remove(let id), .removeOn(let id, _), .removeAs(let id, _, _): slot(id).map(named) ?? false
            case .swap(let id, let to), .swapOn(let id, let to, _):
                slot(id).map { named($0) || $0.alternatives.contains { $0.id == to && named($0.name) } } ?? false
            }
        }
        return PlanAdvice(edits: kept, rejected: rejected + edits.count - kept.count, unsupported: unsupported)
    }

    /// Removes only the exercises the feedback names from a slot that runs others on other days, wherever they show
    /// (seen: "remove brisk walk" → its gym days' wall traverse removed too). On the edit's days when the words name
    /// some, else on every day.
    public func scoped(to feedback: String, context: PlanContext) -> PlanAdvice {
        let text = Self.plain(feedback)
        let everyDay = !Self.namesSessions(text, context: context)
        let scoped = edits.flatMap { edit -> [PlanEdit] in
            let id: Exercise.ID
            var days = Set(Weekday.allCases)
            switch edit {
            case .remove(let slot): id = slot
            case .removeOn(let slot, let some):
                id = slot
                if !everyDay { days = some }
            default: return [edit]
            }
            let shown = context.slots.first { $0.id == id }.map { Array($0.shown.values) } ?? []
            let named = Set(shown.filter { Self.names($0.name, in: text) }.map(\.id))
            guard !named.isEmpty, named.count < Set(shown.map(\.id)).count else { return [edit] }
            return named.sorted().map { .removeAs(slot: id, $0, days) }
        }
        return PlanAdvice(edits: scoped.uniqued(), rejected: rejected, unsupported: unsupported)
    }
}

/// Turns the user's words into gated edits (Strategy: on-device model, Claude).
public protocol PlanAdvisor: Sendable {
    var isAvailable: Bool { get }
    func advise(_ feedback: String, context: PlanContext) async throws -> PlanAdvice
}
