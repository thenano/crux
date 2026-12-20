import Foundation
import Testing

@testable import Domain

struct DayEditTests {
    static let library: [Exercise.ID: Exercise] = [
        "hips": Exercise(id: "hips", name: "Hips", regions: [.hips], demand: .mobility, mode: .reps),
        "circles": Exercise(id: "circles", name: "Circles", regions: [.shoulders], demand: .mobility, mode: .reps),
        "hold": Exercise(id: "hold", name: "Hold", regions: [.hips], demand: .mobility, mode: .timed),
        "laps": Exercise(
            id: "laps", name: "Laps", regions: [.fingers], demand: .endurance, mode: .timed,
            variants: [Variant(equipment: ["climbing-wall"], load: .bodyweight)]),
    ]

    static func rx(_ id: String, _ dose: Dose = .reps(8)) -> Prescription {
        Prescription(exerciseID: id, sets: 2, dose: dose, load: .bodyweight, rest: .seconds(30), targetRPE: RPE(5))
    }

    let items = [rx("hips"), rx("laps", .time(.seconds(600)))]

    func apply(_ edit: DayEdit, on day: Weekday = .saturday) -> [Exercise.ID] {
        edit.apply(to: items, on: day, library: Self.library).map(\.exerciseID)
    }

    @Test func removesOrSwapsOnlyOnItsDays() {
        let sat = Scope(days: [.saturday])
        #expect(apply(DayEdit(slot: "hips", scope: sat)) == ["laps"])
        #expect(apply(DayEdit(slot: "hips", scope: sat), on: .tuesday) == ["hips", "laps"])
        #expect(apply(DayEdit(slot: "laps", scope: sat)) == ["hips"])
        #expect(apply(DayEdit(slot: "hips", to: "circles", scope: sat)) == ["circles", "laps"])
        #expect(apply(DayEdit(slot: "hips", to: "hold", scope: sat)) == ["hips", "laps"])
        #expect(apply(DayEdit(slot: "ghost", scope: sat)) == ["hips", "laps"])
    }

    @Test func scopedEditsSplitByDay() {
        let both = Scope(days: [.sunday, .saturday])
        #expect(
            PlanEdit.removeOn(slot: "hips", both).perDay == [
                .removeOn(slot: "hips", Scope(days: [.saturday])), .removeOn(slot: "hips", Scope(days: [.sunday])),
            ])
        #expect(PlanEdit.swapOn(slot: "hips", to: "circles", both).everywhere == .swap(slot: "hips", to: "circles"))
        #expect(PlanEdit.removeOn(slot: "hips", both).everywhere == .remove(slot: "hips"))
        #expect(PlanEdit.minutes(60).everywhere == .minutes(60))
        #expect(PlanEdit.swapOn(slot: "hips", to: "circles", both).perDay.count == 2)
        #expect(PlanEdit.minutes(60).perDay == [.minutes(60)])
    }

    @Test func setupKeepsOneEditPerSlotAndScope() throws {
        var setup = Setup(
            profile: Profile(
                ageBand: .adult, experience: .intermediate, days: [.saturday], minutesPerSession: 60, locations: []),
            goals: [], locationID: nil, start: .now)
        let sat = Scope(days: [.saturday])
        setup.apply(.removeOn(slot: "hips", sat))
        setup.apply(.swapOn(slot: "hips", to: "circles", sat))
        setup.apply(.removeOn(slot: "hips", Scope(days: [.sunday])))
        #expect(
            setup.dayEdits == [
                DayEdit(slot: "hips", to: "circles", scope: sat), DayEdit(slot: "hips", scope: Scope(days: [.sunday])),
            ])
        let saved = try JSONDecoder().decode(Setup.self, from: JSONEncoder().encode(setup))
        #expect(saved.dayEdits == setup.dayEdits)
    }

    @Test func thePlanTakesDayEditsInOrder() {
        let session = { (day: Weekday) in Session(id: UUID(), day: day, items: self.items) }
        let plan = Plan(
            start: .now,
            blocks: [Block(name: "B", type: .base, weeks: [Week(sessions: [session(.saturday), session(.tuesday)])])])
        let edited = PlanBuilder.dayEdits(
            plan,
            [
                DayEdit(slot: "hips", to: "circles", scope: Scope(days: [.saturday])),
                DayEdit(slot: "laps", scope: Scope(days: [.saturday, .tuesday])),
            ],
            library: Self.library)
        #expect(edited.weeks[0].sessions.map { $0.items.map(\.exerciseID) } == [["circles"], ["hips"]])
        #expect(PlanBuilder.dayEdits(plan, [], library: Self.library) == plan)
    }
}
