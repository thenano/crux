import Foundation
import Testing

@testable import Domain

struct PlannerTests {
    let planner = Planner { Fixture.id }

    /// 1 set of 10 s work + 50 s rest = 60 s.
    func item(_ id: String, sets: Int = 1, dose: Dose = .time(.seconds(10))) -> Prescription {
        Prescription(exerciseID: id, sets: sets, dose: dose, load: .bodyweight, rest: .seconds(50), targetRPE: RPE(7))
    }

    func program(_ phases: [ProgramPhase]) -> Program {
        Program(id: UUID(), goal: "g", exercises: [], phases: phases, claims: [], sources: [])
    }

    func phase(_ name: String, weeks: Int, sessions: Int = 1, items: [Prescription]? = nil, deload: Bool = false)
        -> ProgramPhase
    {
        ProgramPhase(name: name, weeks: weeks, sessionsPerWeek: sessions, items: items ?? [item(name)], deload: deload)
    }

    func blocks(_ s: Schedule) -> [String] {
        s.plan.blocks.map { "\($0.name)×\($0.weeks.count)" }
    }

    @Test func noProgramsIsEmpty() {
        let s = planner.schedule([], days: [.monday], minutesPerSession: 60, start: .distantPast)
        #expect(s.plan.blocks.isEmpty && s.unplaced.isEmpty && s.plan.start == .distantPast)
    }

    @Test func insertsDeloadAfterEveryThreeHardWeeksButNotAtTheEnd() {
        let p = program([phase("Base", weeks: 4), phase("Strength", weeks: 3)])
        let s = planner.schedule([p], days: [.monday], minutesPerSession: 60, start: .distantPast)
        #expect(blocks(s) == ["Base×3", "Deload×1", "Base×1", "Strength×2", "Deload×1", "Strength×1"])
        #expect(s.plan.blocks[1].deload && !s.plan.blocks[0].deload)
    }

    @Test func programDeloadResetsTheCount() {
        let p = program([phase("A", weeks: 3), phase("Rest", weeks: 1, deload: true), phase("B", weeks: 3)])
        let s = planner.schedule([p], days: [.monday], minutesPerSession: 60, start: .distantPast)
        #expect(blocks(s) == ["A×3", "Rest×1", "B×3"])
    }

    @Test func deloadHalvesSetsRoundingUp() {
        let week = Planner.WeekSpec(name: "A", deload: false, sessions: 2, items: [item("a", sets: 5), item("b")])
        let deload = Planner.deload(of: week)
        #expect(deload.items.map(\.sets) == [3, 1] && deload.deload && deload.sessions == 2)
    }

    @Test func spreadsSessionsAcrossDays() {
        let days: [Weekday] = [.monday, .wednesday, .friday, .saturday]
        #expect(Planner.spread(3, over: days) == [.monday, .wednesday, .friday])
        #expect(Planner.spread(2, over: days) == [.monday, .friday])
        #expect(Planner.spread(5, over: [.monday, .tuesday]) == [.monday, .tuesday])
        #expect(Planner.spread(2, over: []).isEmpty)
        #expect(Planner.spread(0, over: days).isEmpty)
    }

    @Test func sideProgramsJoinSessionsThenFreeDaysThenComeBackUnplaced() {
        let primary = program([phase("Climb", weeks: 1, sessions: 2)])
        let elbow = program([phase("Elbow", weeks: 1, sessions: 3)])
        let knee = program([phase("Knee", weeks: 1, sessions: 2)])
        let s = planner.schedule(
            [primary, elbow, knee], days: [.monday, .wednesday, .friday], minutesPerSession: 2, start: .distantPast
        )
        let week = s.plan.weeks[0]
        #expect(week.sessions.map(\.day) == [.monday, .wednesday, .friday])
        #expect(
            week.sessions.map { $0.items.map(\.exerciseID) } == [
                ["Climb", "Elbow"], ["Climb", "Elbow"], ["Elbow", "Knee"],
            ])
        #expect(s.unplaced == [Unplaced(week: 0, programID: knee.id, items: [item("Knee")])])
    }

    @Test func sideProgramStopsWhenItEnds() {
        let primary = program([phase("Climb", weeks: 2)])
        let side = program([phase("Rehab", weeks: 1)])
        let s = planner.schedule([primary, side], days: [.monday], minutesPerSession: 60, start: .distantPast)
        #expect(s.plan.weeks.map { $0.sessions[0].items.count } == [2, 1])
    }

    @Test func estimatesRepsAtSecondsPerRep() {
        // 2 × (10 reps × 3 s + 50 s) = 160 s.
        #expect(planner.duration(of: [item("a", sets: 2, dose: .reps(10))]) == .seconds(160))
    }
}
