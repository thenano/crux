import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

@MainActor
struct PlanWeekTests {
    static var calendar: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    let monday = Date(timeIntervalSinceReferenceDate: 9 * 3_600)
    let hang = Prescription(
        exerciseID: "hang", sets: 2, dose: .time(.seconds(10)), load: .bodyweight, rest: .seconds(60),
        targetRPE: RPE(8))
    let pull = Prescription(
        exerciseID: "pull", sets: 2, dose: .reps(5), load: .bodyweight, rest: .seconds(60), targetRPE: RPE(8))

    func plan() -> (Plan, Session, Session) {
        let a = Session(id: UUID(), day: .monday, items: [hang, pull])
        let b = Session(id: UUID(), day: .thursday, items: [pull])
        let week = Week(sessions: [b, a])
        let plan = Plan(
            start: monday,
            blocks: [
                Block(name: "Strength", type: .base, weeks: [week, week, week]),
                Block(name: "Deload", type: .base, deload: true, weeks: [week]),
            ])
        return (plan, a, b)
    }

    /// Fake build: a session's rows straight from its items, 10 min each.
    static func built(_ kinds: [Exercise.ID: TodayPlan.Kind]) -> (Session) -> TodayPlan? {
        { session in
            let steps = session.items.map {
                Step(
                    exerciseID: $0.exerciseID, set: 1, side: .both, dose: .time(.seconds(600)), load: .bodyweight,
                    recovery: nil, fills: nil)
            }
            return TodayPlan(
                title: "", location: "", steps: steps,
                names: ["hang": "Max hangs", "pull": "Pull-up", "limit": "Limit bouldering", "hips": "Hip flow"],
                slots: Dictionary(uniqueKeysWithValues: session.items.map { ($0.exerciseID, $0.exerciseID) }),
                kinds: kinds)
        }
    }

    @Test func summarisesTheCurrentWeek() {
        let (plan, a, b) = plan()
        let wednesday = monday.addingTimeInterval(9 * 86_400)
        let week = PlanWeek(
            plan: plan, at: wednesday, done: [a.id], built: Self.built([:]), calendar: Self.calendar)!
        #expect(week.block == "Strength" && !week.deload && week.index == 1 && week.total == 4)
        #expect(week.days.map(\.focus) == ["Max hangs", nil, nil, "Pull-up", nil, nil, nil])
        #expect(week.days[0].extra == "pull-up" && week.days[0].minutes == 20 && week.days[3].extra.isEmpty)
        #expect(week.days[0].date == Self.calendar.startOfDay(for: monday).addingTimeInterval(7 * 86_400))
        #expect(week.days.map(\.done) == [true, false, false, false, false, false, false])
        #expect(week.days.map(\.today) == [false, false, true, false, false, false, false])
        #expect(
            week.stages == [
                .init(name: "Strength", weeks: 3, deload: false, current: true, shown: true, first: 0),
                .init(name: "Deload", weeks: 1, deload: true, current: false, shown: false, first: 3),
            ])
        #expect(b.day == .thursday)
    }

    @Test func climbingLeadsTheDayAndMobilityIsOneWord() {
        let limit = Prescription(
            exerciseID: "limit", sets: 1, dose: .reps(1), load: .bodyweight, rest: .zero, targetRPE: RPE(8))
        let hips = Prescription(
            exerciseID: "hips", sets: 1, dose: .reps(1), load: .bodyweight, rest: .zero, targetRPE: RPE(8))
        let s = Session(id: UUID(), day: .tuesday, items: [hang, hips, pull, limit])
        let plan = Plan(start: monday, blocks: [Block(name: "Power", type: .base, weeks: [Week(sessions: [s])])])
        let built = Self.built(["limit": .climbing, "hips": .care])
        let day = PlanWeek(plan: plan, at: monday, done: [], built: built, calendar: Self.calendar)!.days[1]
        #expect(day.focus == "Limit bouldering" && day.extra == "max hangs, pull-up, mobility" && day.minutes == 40)
        let none = PlanWeek(plan: plan, at: monday, done: [], built: { _ in nil }, calendar: Self.calendar)!.days[1]
        #expect(none.focus == "Nothing fits here" && none.minutes == 0)
    }

    @Test func aCragDaySaysClimbOutsideWithItsWarmUp() {
        let (plan, _, _) = plan()
        let crag = { (s: Session) -> TodayPlan? in
            var p = Self.built([:])(s)!
            p.climbOutside()
            return p
        }
        let day = PlanWeek(plan: plan, at: monday, done: [], built: crag, calendar: Self.calendar)!.days[0]
        #expect(day.focus == "Climb outside" && day.extra == "20m warm-up" && day.outside && day.minutes == 20)
        #expect(PlanView.icon("Gym") == "dumbbell" && PlanView.icon("Home board") == "house")
        #expect(PlanView.icon("Travel kit") == "suitcase" && PlanView.icon("Crag") == "mountain.2")
        #expect(PlanView.icon("Barn") == "mappin")
        #expect(
            ImageRenderer(content: DayRow(day: day).frame(width: 390)).cgImage != nil)
    }

    @Test func stepsToAnyWeekOfThePlan() {
        let (plan, _, _) = plan()
        let last = PlanWeek(
            plan: plan, showing: 3, at: monday, done: [], built: Self.built([:]), calendar: Self.calendar)!
        #expect(last.block == "Deload" && last.deload && last.index == 3)
        #expect(last.days.allSatisfy { !$0.today } && last.stages.map(\.shown) == [false, true])
        let clamped = PlanWeek(
            plan: plan, showing: 9, at: monday, done: [], built: Self.built([:]), calendar: Self.calendar)!
        #expect(clamped.index == 3)
    }

    @Test func everyDeloadIsItsOwnStage() {
        let (_, a, _) = plan()
        let week = Week(sessions: [a])
        let split = Plan(
            start: monday,
            blocks: [
                Block(name: "Base", type: .base, weeks: [week, week, week]),
                Block(name: "Deload", type: .base, deload: true, weeks: [week]),
                Block(name: "Base", type: .base, weeks: [week]),
                Block(name: "Deload 1", type: .base, deload: true, weeks: [week]),
                Block(name: "Peak", type: .base, weeks: [week, week]),
                Block(name: "Deload", type: .base, deload: true, weeks: [week]),
            ])
        let fifth = monday.addingTimeInterval(4 * 7 * 86_400)
        let stages = PlanWeek(plan: split, at: fifth, done: [], built: { _ in nil }, calendar: Self.calendar)!.stages
        #expect(stages.map(\.name) == ["Base", "Deload", "Base", "Deload 1", "Peak", "Deload"])
        #expect(stages.map(\.weeks) == [3, 1, 1, 1, 2, 1])
        #expect(stages.map(\.current) == [false, false, true, false, false, false])
        #expect(stages.map(\.first) == [0, 3, 4, 5, 6, 8])
        let shownWeek = PlanWeek(
            plan: split, showing: 6, at: fifth, done: [], built: { _ in nil }, calendar: Self.calendar)!
        #expect(PlanView.shown(shownWeek) == 4 && shownWeek.stages[4].shown && !shownWeek.stages[0].shown)
        #expect(shownWeek.stages.map(PlanView.border) == [.clear, .clear, .clear, .clear, Palette.text, .clear])
        #expect(stages.map(PlanView.border)[2] == Palette.accent)
        #expect(stages.map(PlanView.weeks) == ["wk 1–3", "wk 4", "wk 5", "wk 6", "wk 7–8", "wk 9"])
    }

    @Test func nothingAfterThePlan() {
        let (plan, _, _) = plan()
        #expect(
            PlanWeek(
                plan: plan, at: monday.addingTimeInterval(40 * 86_400), done: [], built: { _ in nil },
                calendar: Self.calendar)
                == nil)
    }

    @Test func longBlockNamesSplitIntoTileAndTheme() {
        #expect(PlanView.split("Block 1: Max hangs") == ("Block 1", "Max hangs"))
        #expect(PlanView.split("Phase 1 - Calm, isometric") == ("Phase 1", "Calm, isometric"))
        #expect(PlanView.split("Phase 1 – Calm") == ("Phase 1", "Calm"))
        #expect(PlanView.split("Deload") == ("Deload", "Deload"))
    }

    @Test func renders() {
        let (plan, a, _) = plan()
        let week = PlanWeek(plan: plan, at: monday, done: [a.id], built: Self.built([:]), calendar: Self.calendar)
        #expect(
            ImageRenderer(
                content: PlanView(
                    week: week, open: { _ in }, close: {}, step: { _ in }, showStage: { _ in }, opened: { _ in },
                    change: { _ in }, feedback: {}, edit: {}
                )
                .frame(
                    width: 390, height: 844)
            )
            .cgImage != nil)
        #expect(
            ImageRenderer(
                content: PlanView(
                    week: nil, open: { _ in }, close: {}, step: { _ in }, showStage: { _ in }, opened: { _ in },
                    change: { _ in }, feedback: {}, edit: {}
                )
                .frame(
                    width: 390, height: 844)
            )
            .cgImage != nil)
    }
}
