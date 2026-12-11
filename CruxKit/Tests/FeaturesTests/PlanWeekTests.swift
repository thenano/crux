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
                Block(name: "Strength", weeks: [week, week, week]), Block(name: "Deload", deload: true, weeks: [week]),
            ])
        return (plan, a, b)
    }

    @Test func summarisesTheCurrentWeek() {
        let (plan, a, b) = plan()
        let wednesday = monday.addingTimeInterval(9 * 86_400)
        let week = PlanWeek(
            plan: plan, at: wednesday, done: [a.id], names: ["hang": "Max hang"], calendar: Self.calendar)!
        #expect(week.block == "Strength" && !week.deload && week.week == 2 && week.weeks == 3)
        #expect(week.days.map(\.planned) == [true, false, false, true, false, false, false])
        #expect(week.days.map(\.done) == [true, false, false, false, false, false, false])
        #expect(week.days.map(\.today) == [false, false, true, false, false, false, false])
        #expect(
            week.sessions == [
                .init(day: .monday, names: "Max hang, pull", done: true),
                .init(day: .thursday, names: "pull", done: false),
            ])
        #expect(week.progress == [1, 0.5, 0])
        #expect(
            week.stages == [
                .init(name: "Strength", weeks: 3, deload: false, current: true, names: ["Max hang", "pull"]),
                .init(name: "Deload", weeks: 1, deload: true, current: false, names: ["Max hang", "pull"]),
            ])
        #expect(b.day == .thursday)
    }

    @Test func aPhaseSplitAroundARecoveryWeekIsOneStage() {
        let (_, a, _) = plan()
        let week = Week(sessions: [a])
        let split = Plan(
            start: monday,
            blocks: [
                Block(name: "Base", weeks: [week, week, week]), Block(name: "Deload", deload: true, weeks: [week]),
                Block(name: "Base", weeks: [week]), Block(name: "Deload 1", deload: true, weeks: [week]),
                Block(name: "Peak", weeks: [week, week]), Block(name: "Deload", deload: true, weeks: [week]),
            ])
        let fifth = monday.addingTimeInterval(4 * 7 * 86_400)
        let stages = PlanWeek(plan: split, at: fifth, done: [], names: [:], calendar: Self.calendar)!.stages
        #expect(stages.map(\.name) == ["Base", "Deload 1", "Peak", "Deload"])
        #expect(stages.map(\.weeks) == [5, 1, 2, 1] && stages.map(\.current) == [true, false, false, false])
    }

    @Test func nothingAfterThePlan() {
        let (plan, _, _) = plan()
        #expect(
            PlanWeek(
                plan: plan, at: monday.addingTimeInterval(40 * 86_400), done: [], names: [:], calendar: Self.calendar)
                == nil)
    }

    @Test func renders() {
        let (plan, a, _) = plan()
        let week = PlanWeek(plan: plan, at: monday, done: [a.id], names: [:], calendar: Self.calendar)
        #expect(
            ImageRenderer(
                content: PlanView(
                    week: week, open: { _ in }, openStage: { _ in }, played: {}, change: { _ in }, edit: {}
                )
                .frame(
                    width: 390, height: 844)
            )
            .cgImage != nil)
        #expect(
            ImageRenderer(
                content: PlanView(
                    week: nil, open: { _ in }, openStage: { _ in }, played: {}, change: { _ in }, edit: {}
                )
                .frame(
                    width: 390, height: 844)
            )
            .cgImage != nil)
    }
}
