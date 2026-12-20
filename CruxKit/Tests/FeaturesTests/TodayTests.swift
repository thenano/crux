import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

@MainActor
struct TodayTests {
    static func step(
        _ id: Exercise.ID, set: Int = 1, side: Side = .both, dose: Dose, load: Load = .bodyweight,
        recovery: Int? = nil, fills: Exercise.ID? = nil
    ) -> Step {
        Step(
            exerciseID: id, set: set, side: side, dose: dose, load: load, recovery: recovery.map { .seconds($0) },
            fills: fills)
    }

    static let steps = [
        step("hang", dose: .time(.seconds(10)), load: .edge(mm: 20, kg: 2), recovery: 120),
        step("hips", dose: .reps(8), fills: "hang"),
        step("hang", set: 2, dose: .time(.seconds(10)), load: .edge(mm: 20, kg: 2), recovery: 120),
        step("rep", dose: .intervals(reps: 6, on: .seconds(7), off: .seconds(3)), recovery: 60),
        step("pull", side: .left, dose: .reps(5), recovery: 10),
        step("pull", side: .right, dose: .reps(5)),
    ]
    static let names: [Exercise.ID: String] = ["hang": "Max hang", "hips": "Hip openers", "pull": "One-arm row"]

    @Test func groupsSetsPerExerciseInOrder() {
        let plan = TodayPlan(title: "Fingers", location: "Home", steps: Self.steps, names: Self.names)
        #expect(
            plan.rows == [
                .init(name: "Max hang", dose: "2 × 10s", load: "20 mm · +2 kg", inRest: false),
                .init(name: "Hip openers", dose: "1 × 8", load: "", inRest: true),
                .init(name: "rep", dose: "1 × 6 reps 7:3", load: "", inRest: false),
                .init(name: "One-arm row", dose: "1 × 5", load: "", inRest: false),
            ])
    }

    @Test func rowsCarryTheirHowTo() {
        let plan = TodayPlan(
            title: "Fingers", location: "Home", steps: Self.steps, names: Self.names, howTo: ["hang": ["Half-crimp"]])
        #expect(plan.rows.map(\.cues) == [["Half-crimp"], [], [], []])
    }

    @Test func splitsIntoPartsInPlanOrderWithTheirMinutes() {
        let climb = Self.step("limit", dose: .time(.seconds(240)), recovery: 180)
        let plan = TodayPlan(
            title: "", location: "", steps: Self.steps + [climb], names: Self.names,
            order: ["pull", "rep", "hang", "hips", "limit"],
            kinds: ["hang": .strength, "hips": .care, "rep": .strength, "pull": .strength, "limit": .climbing])
        #expect(plan.parts.map(\.part) == [.strength, .climbing])
        #expect(plan.parts[0].rows.map(\.name) == ["One-arm row", "rep", "Max hang", "Hip openers"])
        #expect(plan.parts[0].rows[3].kind == .care && plan.parts[1].rows[0].kind == .climbing)
        #expect(plan.parts.map(\.minutes) == [7, 7] && plan.minutes == 14)
        #expect(plan.rows.map(\.name).last == "limit")
    }

    @Test func aDoneSessionShowsWhatWasLogged() {
        let log = SessionLog(
            id: UUID(), sessionID: UUID(), date: .now,
            sets: [
                SetLog(exerciseID: "row", side: .left, load: .addedKg(10), dose: .reps(8)),
                SetLog(exerciseID: "row", side: .right, load: .addedKg(10), dose: .reps(8)),
                SetLog(exerciseID: "boulder", load: .bodyweight, dose: .time(.seconds(600))),
                SetLog(exerciseID: "row", side: .left, load: .addedKg(10), dose: .reps(8)),
                SetLog(exerciseID: "hips", load: .bodyweight, dose: .reps(5), skipped: true),
            ], place: "Gym", minutes: 42)
        let plan = TodayPlan(logged: log, names: ["row": "One-arm row"], kinds: ["boulder": .climbing])
        #expect(plan.location == "Gym" && plan.minutes == 42 && plan.session == log.sessionID && plan.done)
        #expect(plan.rows.map(\.name) == ["One-arm row", "boulder"] && plan.rows.map(\.dose) == ["2 × 8", "1 × 600s"])
        #expect(plan.rows[0].load == "+10 kg" && plan.rows[1].load.isEmpty && plan.rows.allSatisfy { $0.slot == nil })
        #expect(plan.parts.map(\.part) == [.strength, .climbing] && plan.parts.allSatisfy { $0.minutes == 0 })
        let old = TodayPlan(logged: SessionLog(id: UUID(), sessionID: UUID(), date: .now), names: [:], kinds: [:])
        #expect(old.location.isEmpty && old.minutes == 0 && old.rows.isEmpty)
    }

    @Test func aCragDayEndsInOpenClimbingOutside() {
        var plan = TodayPlan(title: "", location: "Crag", steps: Self.steps, names: Self.names)
        let warm = plan.minutes
        plan.climbOutside()
        #expect(plan.outside && plan.minutes == warm && plan.parts.last?.part == .climbing)
        #expect(plan.parts.last?.rows.map(\.name) == ["Climb outside"] && plan.parts.last?.minutes == 0)
    }

    @Test func estimatesMinutesFromMainWorkAndRests() {
        // hang 2×(10+120) + rep (57+60) + pull (15+10) + (15) = 260+117+40 = 417s → 7 min
        let plan = TodayPlan(title: "Fingers", location: "Home", steps: Self.steps, names: Self.names)
        #expect(plan.minutes == 7)
        #expect(TodayPlan(title: "", location: "", steps: [], names: [:]).minutes == 0)
    }
}
