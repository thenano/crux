/// What a crag day's climbing is for, from the plan's block: volume first, then limit moves, then linked burns, then
/// sends (Anderson & Anderson, *The Rock Climber's Training Manual*: base, strength/power, power endurance,
/// performance). Intensity stays relative to the climber's own limit, never a grade.
public enum CragFocus: CaseIterable, Sendable {
    case mileage, limit, burns, send, easy

    /// Reads the block's name; deloads are easy, and rehab keeps the day to easy mileage at most.
    public init(block name: String, deload: Bool, rehab: Bool) {
        let n = name.lowercased()
        let has = { (words: [String]) in words.contains { n.contains($0) } }
        self =
            if deload || has(["deload", "retest", "rest week"]) { .easy } else if rehab {
                .mileage
            } else if has(["perform", "send", "taper", "redpoint"]) {
                .send
            } else if has(["endurance build", "power-endurance", "power endurance", "strength-endurance", "interval"]) {
                .burns
            } else if has(["base", "foundation", "aerobic"]) {
                .mileage
            } else if has(["max", "strength", "power", "limit", "campus", "intensif", "recruit"]) { .limit } else {
                .mileage
            }
    }

    /// Title and how to climb it. Rests between redpoint burns follow coaching practice (20–45 min).
    public func describe(bouldering: Bool) -> (title: String, detail: String) {
        switch (self, bouldering) {
        case (.mileage, false): ("Mileage", "Lots of routes well below your limit. Onsight, short rests.")
        case (.mileage, true): ("Mileage", "Lots of problems well below your limit. Flash, short rests.")
        case (.limit, false):
            ("Crux work", "Work the hardest moves of a project. Rest 3–5 min; stop when moves get sloppy.")
        case (.limit, true): ("Limit bouldering", "Problems at your limit. Rest 3–5 min; stop when moves get sloppy.")
        case (.burns, false): ("Redpoint burns", "Link sections of a project. 3–5 burns, rest 20 min or more.")
        case (.burns, true): ("Linked problems", "Hard problems back to back. 4–6 rounds, rest 5 min.")
        case (.send, false): ("Redpoint", "2–4 full attempts on your project. Rest 20–45 min; stop when quality drops.")
        case (.send, true): ("Send day", "Full goes at your project. Rest 5 min or more; stop when quality drops.")
        case (.easy, _): ("Easy day", "Easy climbing only, nothing near your limit.")
        }
    }
}
