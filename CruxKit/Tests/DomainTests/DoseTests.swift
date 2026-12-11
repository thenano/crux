import Testing

@testable import Domain

struct DoseTests {
    let repeaters = Dose.intervals(reps: 6, on: .seconds(7), off: .seconds(3))

    @Test func timedLengthLeavesOutTheLastOff() {
        #expect(repeaters.length == .seconds(57))
        #expect(Dose.time(.seconds(10)).length == .seconds(10) && Dose.reps(8).length == nil)
    }

    @Test func intervalPhaseFollowsElapsedTime() {
        #expect(repeaters.interval(after: .zero) == Interval(rep: 1, on: true, left: .seconds(7), length: .seconds(7)))
        #expect(
            repeaters.interval(after: .seconds(8))
                == Interval(rep: 1, on: false, left: .seconds(2), length: .seconds(3)))
        #expect(
            repeaters.interval(after: .seconds(10))
                == Interval(rep: 2, on: true, left: .seconds(7), length: .seconds(7)))
        #expect(
            repeaters.interval(after: .seconds(56))
                == Interval(rep: 6, on: true, left: .seconds(1), length: .seconds(7)))
        #expect(repeaters.interval(after: .seconds(90)) == Interval(rep: 6, on: true, left: .zero, length: .seconds(7)))
        #expect(Dose.time(.seconds(10)).interval(after: .zero) == nil)
    }

    @Test func repsStartedCountWhatWasDone() {
        #expect(repeaters.done(after: .seconds(9)) == .intervals(reps: 1, on: .seconds(7), off: .seconds(3)))
        #expect(repeaters.done(after: .seconds(11)) == .intervals(reps: 2, on: .seconds(7), off: .seconds(3)))
        #expect(repeaters.done(after: .seconds(500)) == repeaters)
        #expect(Dose.time(.seconds(10)).done(after: .seconds(4)) == .time(.seconds(4)))
        #expect(Dose.reps(5).done(after: .seconds(4)) == .reps(5))
    }

    @Test func intervalsRoundTrip() throws {
        #expect(try Fixture.roundTrip(repeaters) == repeaters)
    }

    @Test func timingCountsIntervalsAndASideSwitch() {
        let timing = SessionTiming()
        #expect(timing.work(repeaters) == .seconds(57))
        let lift = Prescription(
            exerciseID: "x", sets: 1, dose: repeaters, load: .edgeLift(mm: 20, kg: 20), rest: .seconds(120),
            targetRPE: RPE(7))
        // 57 s left + 10 s switch + 57 s right + 120 s rest.
        #expect(timing.length(of: lift, exercise: nil) == .seconds(244))
    }

    @Test func progressionScalesIntervalRepsAndSpotsShortSets() {
        #expect(
            RPEProgression.scale(repeaters, harder: true, pct: 0.05)
                == .intervals(reps: 7, on: .seconds(7), off: .seconds(3)))
        #expect(RPEProgression.short(.intervals(reps: 4, on: .seconds(7), off: .seconds(3)), of: repeaters))
        #expect(!RPEProgression.short(repeaters, of: repeaters))
    }

    @Test(arguments: [
        (Dose.intervals(reps: 6, on: .seconds(7), off: .seconds(3)), true),
        (.intervals(reps: 0, on: .seconds(7), off: .seconds(3)), false),
        (.intervals(reps: 6, on: .zero, off: .seconds(3)), false),
        (.intervals(reps: 6, on: .seconds(7), off: .seconds(-1)), false),
        (.intervals(reps: 6, on: .seconds(7), off: .seconds(601)), false),
        (.intervals(reps: 100, on: .seconds(60), off: .seconds(60)), false),
    ])
    func gateBoundsIntervals(_ dose: Dose, _ ok: Bool) {
        #expect(ResearchGate.isSane(dose) == ok)
    }

    @Test func fingerIntervalsCapEachHangAtSixtySeconds() {
        let edge = Load.edge(mm: 20, kg: 0)
        #expect(ResearchGate.isSane(edge, .intervals(reps: 6, on: .seconds(60), off: .seconds(10))))
        #expect(!ResearchGate.isSane(edge, .intervals(reps: 6, on: .seconds(61), off: .seconds(10))))
    }
}
