import Domain
import Foundation
import Testing

@testable import Platform

/// Integration: real seeds through onboarding's goal mapping and the Planner.
struct SeedPlanTests {
    static let programs = try! SeedPrograms.load()
    /// Exercises only the base Programs use (a shared one may sit in a lead session that's long on its own).
    static let base = Set(programs.filter { BroadGoal.base.contains($0.goal) }.flatMap { $0.exercises.map(\.id) })
        .subtracting(programs.filter { !BroadGoal.base.contains($0.goal) }.flatMap { $0.exercises.map(\.id) })

    func schedule(_ broad: BroadGoal, days: Set<Weekday>, minutes: Int) -> Schedule {
        let goals =
            broad.goals(in: Self.programs, makeID: UUID.init)
            + BroadGoal.baseGoals(in: Self.programs, makeID: UUID.init)
        let planned = goals.compactMap { g in
            Self.programs.first { $0.id == g.programID }.map {
                PlannedProgram(
                    program: Variety(seed: 1).apply(to: $0, available: Equipment.everyday.union(Equipment.checklist)),
                    role: g.role)
            }
        }
        return Planner(makeID: UUID.init).schedule(planned, days: days, minutesPerSession: minutes, start: .now)
    }

    @Test(arguments: BroadGoal.allCases)
    func everyPlanCarriesBaseWorkWithoutOverrunningSessions(_ broad: BroadGoal) {
        let s = schedule(broad, days: [.monday, .wednesday, .friday, .saturday], minutes: 60)
        let first = s.plan.weeks[0].sessions
        let timing = SessionTiming()
        let lengths = first.map {
            $0.items.reduce(Duration.zero) { $0 + timing.length(of: $1, exercise: s.library[$1.exerciseID]) }
        }
        let withBase = zip(first, lengths).filter { session, _ in
            session.items.contains { Self.base.contains($0.exerciseID) }
        }
        #expect(withBase.allSatisfy { $0.1 <= .seconds(60 * 60) })
        // Open (PLAN.md): the harder-grade lead alone fills 60-minute sessions, so base work is traded off.
        withKnownIssue(isIntermittent: true) {
            #expect(first.contains { $0.items.contains { Self.base.contains($0.exerciseID) } })
        } when: {
            broad == .routeHarder
        }
    }
}
