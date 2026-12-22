import Foundation

public struct SetLog: Hashable, Codable, Sendable {
    public var exerciseID: Exercise.ID
    public var side: Side
    public var load: Load
    public var dose: Dose
    public var rpe: RPE?
    public var pain: Pain?
    public var skipped: Bool
    /// The dose set out, when `dose` is what was done; nil in logs from before it was kept.
    public var target: Dose?
    /// The Program's dose and load before progression; nil in older logs.
    public var planned: Planned?
    /// How it was loaded: a place without weights has its own history. Nil in older logs.
    public var variant: LoadKind?

    public init(
        exerciseID: Exercise.ID, side: Side = .both, load: Load, dose: Dose, rpe: RPE? = nil, pain: Pain? = nil,
        skipped: Bool = false, target: Dose? = nil, planned: Planned? = nil,
        variant: LoadKind? = nil
    ) {
        self.exerciseID = exerciseID
        self.side = side
        self.load = load
        self.dose = dose
        self.rpe = rpe
        self.pain = pain
        self.skipped = skipped
        self.target = target
        self.planned = planned
        self.variant = variant
    }
}

/// Post-session volume answer.
public enum VolumeFeel: String, CaseIterable, Codable, Sendable {
    case tooMuch, right, more
}

public struct SessionLog: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var sessionID: Session.ID
    public var date: Date
    public var sets: [SetLog]
    public var rpe: RPE?
    /// 1–5 feel scale.
    public var enjoyment: Int?
    public var volume: VolumeFeel?
    public var note: String?
    /// Where it was done and how long it took, so later plan changes don't rewrite history.
    public var place: String?
    public var minutes: Int?
    /// How the user felt before it, if they said.
    public var readiness: Readiness?
    /// Saved while the workout still ran: its sets count, but the session isn't done. Nil once finished.
    public var unfinished: Bool?

    public init(
        id: UUID, sessionID: Session.ID, date: Date, sets: [SetLog] = [], rpe: RPE? = nil, enjoyment: Int? = nil,
        volume: VolumeFeel? = nil, note: String? = nil, place: String? = nil, minutes: Int? = nil,
        readiness: Readiness? = nil, unfinished: Bool? = nil
    ) {
        self.unfinished = unfinished
        self.readiness = readiness
        self.place = place
        self.minutes = minutes
        self.id = id
        self.sessionID = sessionID
        self.date = date
        self.sets = sets
        self.rpe = rpe
        self.enjoyment = enjoyment
        self.volume = volume
        self.note = note
    }
}
