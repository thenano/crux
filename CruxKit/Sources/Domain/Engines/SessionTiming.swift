/// How long prescribed work takes. Shared by the Planner (fitting sessions) and the Interleaver (filling rests).
public struct SessionTiming: Hashable, Sendable {
    public var secondsPerRep: Duration
    /// Setup time added to every filler set.
    public var transition: Duration

    public init(secondsPerRep: Duration = .seconds(3), transition: Duration = .seconds(15)) {
        self.secondsPerRep = secondsPerRep
        self.transition = transition
    }

    /// One set's work on one side.
    public func work(_ dose: Dose) -> Duration {
        switch dose {
        case .time(let t): t
        case .reps(let n): secondsPerRep * n
        }
    }

    /// Every set's work (both sides when sided or one-handed) plus its rest.
    public func length(of item: Prescription, exercise: Exercise?) -> Duration {
        (work(item.dose) * Self.sides(item, exercise) + item.rest) * item.sets
    }

    static func sides(_ item: Prescription, _ exercise: Exercise?) -> Int {
        exercise?.sided == true || item.load.isOneHanded ? 2 : 1
    }
}
