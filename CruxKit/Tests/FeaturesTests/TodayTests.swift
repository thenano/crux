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
