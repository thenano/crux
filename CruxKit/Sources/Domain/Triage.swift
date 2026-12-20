import Foundation

/// Where it hurts, as people say it; each loads one planner region, but `other`, which is typed and researched.
public enum BodyArea: String, CaseIterable, Codable, Sendable {
    case finger, wrist, elbow, shoulder, neck, back, hip, knee, ankle, other

    public var title: String {
        switch self {
        case .ankle: "Foot and ankle"
        case .other: "Somewhere else"
        default: rawValue.capitalized
        }
    }

    /// The area typed words read as a pain in ("old wrist fracture"): the one they name, else `other`. Nil when they
    /// don't read as a pain.
    public init?(painIn text: String) {
        let words = text.words(stemmed: true)
        guard !words.isDisjoint(with: Self.painWords) else { return nil }
        self = Self.allCases.first { !words.isDisjoint(with: $0.names) } ?? .other
    }

    /// Words that name the area, stemmed.
    var names: Set<String> {
        switch self {
        case .ankle: ["ankle", "foot", "feet", "toe", "heel"]
        default: [rawValue]
        }
    }

    /// Stemmed: a trailing "s" is dropped from longer words.
    static let painWords: Set<String> = [
        "pain", "painful", "hurt", "sore", "ache", "achy", "injury", "injured", "fracture", "fractured", "broke",
        "broken", "surgery", "sprain", "sprained", "strain", "strained", "tear", "torn", "tendinitis",
        "tendonitis", "tendinopathy", "arthritis",
    ]

    /// The area a body region's pain is triaged under, if any.
    public init?(region: Region) {
        guard let area = Self.allCases.first(where: { $0.region == region }) else { return nil }
        self = area
    }

    /// The red flags asked about here: the shared ones plus this area's own.
    public var redFlags: [RedFlag] {
        switch self {
        case .wrist: RedFlag.shared + [.thumbTenderAfterFall, .thumbWontMove]
        case .neck: RedFlag.shared + [.clumsyHands]
        default: RedFlag.shared
        }
    }

    /// Has a left and a right; the back and neck don't.
    public var sided: Bool { self != .back && self != .neck }

    /// Nil for `other`: nothing in the plan is capped until research says what it loads.
    public var region: Region? {
        switch self {
        case .finger: .fingers
        case .wrist: .wrists
        case .elbow: .elbows
        case .shoulder: .shoulders
        case .neck: .neck
        case .back: .core
        case .hip: .hips
        case .knee, .ankle: .legs
        case .other: nil
        }
    }

    /// The first triage question; every path ends at a goal (a bundled seed, or text for research).
    public var triage: Triage {
        switch self {
        case .finger:
            .ask(
                "Where does it hurt most?",
                [
                    ("Base of the finger, worse crimping", .goal(Triage.a2)),
                    ("Palm or finger, worse in pockets or open hand", .goal(Triage.flexor)),
                    ("Not sure", .goal("Finger pain in climbers")),
                ])
        case .elbow:
            .ask(
                "Which side of the elbow?",
                [
                    ("Inside (palm side)", .goal(Triage.golfers)),
                    ("Outside (back of hand side)", .goal(Triage.tennis)),
                    ("Front, into the biceps", .goal(Triage.biceps)),
                    ("Not sure", .goal("Elbow pain in climbers")),
                ])
        case .shoulder:
            .ask(
                "When does it hurt?",
                [
                    ("Reaching overhead or out wide", .goal(Triage.impingement)),
                    ("Front of the shoulder when pulling", .goal(Triage.biceps)),
                    ("Not sure", .goal("Shoulder pain in climbers")),
                ])
        case .wrist:
            .ask(
                "What's it like?",
                [
                    (
                        "Pinky side, worse on slopers, underclings or twisting",
                        .goal("Ulnar-sided (pinky-side) wrist pain in climbers")
                    ),
                    ("Thumb side, worse pinching", .goal("Thumb-side wrist pain in climbers")),
                    (
                        "Back of the wrist, worse mantling or pressing up",
                        .goal("Back-of-wrist pain when loading the wrist bent back")
                    ),
                    (
                        "Old fracture or surgery, plate or screws",
                        .goal("Wrist pain after a healed distal radius fracture or plate")
                    ),
                    ("Not sure", .goal("Wrist pain in climbers")),
                ])
        case .neck:
            .ask(
                "What's it like?",
                [
                    ("Stiff or sore from belaying, looking up", .goal("Belayer's neck: neck pain from looking up")),
                    ("Pain or tingling into the arm", .goal("Neck pain with arm tingling or pain")),
                    ("Not sure", .goal("Neck pain in climbers")),
                ])
        case .back:
            .ask(
                "Where?",
                [
                    ("Low back", .goal("Low back pain: strength and mobility")),
                    ("Upper back", .goal("Upper back pain: strength and mobility")),
                ])
        case .hip:
            .ask(
                "What's it like?",
                [
                    ("Stiff, worse after sitting", .goal("Hip stiffness: range of motion and strength")),
                    ("Pinching in high steps or drop knees", .goal("Hip impingement in climbers")),
                    ("Not sure", .goal("Hip pain in climbers")),
                ])
        case .knee:
            .ask(
                "What's it like?",
                [
                    ("Stiff and achy, arthritis", .goal("Knee osteoarthritis: range of motion and strength")),
                    ("Front of the knee, stairs or squats", .goal("Patellofemoral knee pain")),
                    ("Twisted, heel or drop knee", .goal("Knee strain from heel hooks or drop knees")),
                    ("Not sure", .goal("Knee pain in climbers")),
                ])
        case .ankle:
            .ask(
                "What's it like?",
                [
                    ("Rolled it, a sprain", .goal("Ankle sprain rehab and return to climbing")),
                    ("Sore after falls or landings", .goal("Ankle and heel pain after bouldering falls")),
                    (
                        "Toes or forefoot sore from tight shoes",
                        .goal("Toe and forefoot pain from tight climbing shoes")
                    ),
                    ("Not sure", .goal("Foot and ankle pain in climbers")),
                ])
        case .other:
            .describe("What is it, in a few words?")
        }
    }
}

/// A short tap-through that turns a sore area into a specific goal, offline. Unclear answers end at a general goal
/// for research to refine.
public indirect enum Triage: Hashable, Sendable {
    case ask(String, [Answer])
    /// Typed: the words become the goal.
    case describe(String)
    case goal(String)

    public struct Answer: Hashable, Sendable {
        public let label: String
        public let next: Triage

        public init(label: String, next: Triage) {
            self.label = label
            self.next = next
        }
    }

    static func ask(_ question: String, _ answers: [(String, Triage)]) -> Self {
        .ask(question, answers.map { Answer(label: $0.0, next: $0.1) })
    }

    static let a2 = "A2 pulley strain rehab and return to climbing"
    static let flexor = "Finger flexor tendon or lumbrical strain return to climbing"
    static let golfers = "Medial elbow tendinopathy (golfer's elbow)"
    static let tennis = "Lateral elbow tendinopathy (tennis elbow)"
    static let biceps = "Biceps tendinopathy and mid-biceps pain in climbers"
    static let impingement = "Shoulder impingement and rotator cuff resilience for climbers"
}

/// How a sore area affects training: only `limits` cuts exercises.
public enum PainImpact: String, CaseIterable, Codable, Sendable {
    /// Stops or limits training: an active condition, rehab first.
    case limits
    /// Long-term, trained around: care work plus a condition that waits for a flare-up.
    case chronic
    /// Fine, just wants it better: care work only.
    case improve

    public var title: String {
        switch self {
        case .limits: "Stops or limits training"
        case .chronic: "Long-term, I train around it"
        case .improve: "Fine, I just want it better"
        }
    }
}

/// One answered pain: what it resolved to and how it affects training. `region` is nil for a pain typed somewhere
/// not listed (research decides what it loads) and for care with no condition, kept from a saved setup.
public struct Ailment: Hashable, Sendable {
    public var goal: String
    public var region: Region?
    public var side: Side
    public var impact: PainImpact
    public var redFlags: Set<RedFlag>

    public init(
        goal: String, region: Region?, side: Side = .both, impact: PainImpact, redFlags: Set<RedFlag> = []
    ) {
        self.goal = goal
        self.region = region
        self.side = side
        self.impact = impact
        self.redFlags = redFlags
    }

    public var needsProfessional: Bool { !redFlags.isEmpty }

    /// The goal (its bundled seed if there is one, else kept for research) and, unless it's care only, the condition.
    /// Limits rehab first; care fits in as maintenance.
    public func resolve(in programs: [Program], makeID: () -> UUID, now: Date) -> (Goal, Condition?) {
        let goal = Goal(
            id: makeID(), text: self.goal, role: impact == .limits ? .rehab : .maintenance,
            programID: programs.first { $0.goal == self.goal }?.id)
        guard impact != .improve, let region else { return (goal, nil) }
        var condition = Condition(
            id: makeID(), region: region, side: side, pain: Pain(0), redFlags: redFlags, goalID: goal.id,
            chronic: impact == .chronic, since: now)
        condition.tissue = self.goal == Triage.a2 ? .pulley : nil
        return (goal, condition)
    }
}
