/// How long prescribed work takes. Shared by the Planner (fitting sessions) and the Interleaver (filling rests).
public struct SessionTiming: Hashable, Sendable {
    public var secondsPerRep: Duration
    /// Setup time added to every filler set.
    public var transition: Duration
    /// Rest between the left and right side of one set.
    public var sideSwitch: Duration

    public init(
        secondsPerRep: Duration = .seconds(3), transition: Duration = .seconds(15), sideSwitch: Duration = .seconds(10)
    ) {
        self.secondsPerRep = secondsPerRep
        self.transition = transition
        self.sideSwitch = sideSwitch
    }

    /// One set's work on one side.
    public func work(_ dose: Dose) -> Duration {
        dose.length ?? secondsPerRep * Self.reps(dose)
    }

    /// Every set's work (both sides, with the switch, when sided or one-handed) plus its rest.
    public func length(of item: Prescription, exercise: Exercise?) -> Duration {
        let sides = Self.sides(item, exercise)
        return (work(item.dose) * sides + sideSwitch * (sides - 1) + item.rest) * item.sets
    }

    static func reps(_ dose: Dose) -> Int {
        if case .reps(let n) = dose { n } else { 0 }
    }

    static func sides(_ item: Prescription, _ exercise: Exercise?) -> Int {
        exercise?.sided == true || item.load.isOneHanded ? 2 : 1
    }
}
