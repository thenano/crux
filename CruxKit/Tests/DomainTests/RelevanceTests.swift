import Foundation
import Testing

@testable import Domain

struct RelevanceTests {
    @Test func modelEditsMustBeAboutWhatWasSaid() {
        let context = PlanContext(
            slots: [
                .init(id: "pulls", name: "Block pulls (half crimp)", alternatives: [("hangs", "Max hangs")]),
                .init(id: "row", name: "Inverted row", alternatives: []),
            ],
            minuteChoices: [60, 150], minutes: 60, days: [.monday, .friday], order: [.strength, .climbing],
            place: "Gym", equipment: ["dumbbell"], week: [], places: ["Gym", "Crag"])
        let junk = PlanAdvice(
            edits: [
                .minutes(150), .order([.strength, .climbing]), .place(.friday, "Crag"), .days([.monday]),
                .lacks("dumbbell"), .sets(-1), .remove(slot: "row"), .swap(slot: "pulls", to: "hangs"),
                .remove(slot: "gone"), .swap(slot: "gone", to: "hangs"),
            ], rejected: 1, unsupported: ["x"])
        let stale = junk.relevant(to: "The block pulls feel stale", context: context)
        #expect(
            stale.edits == [.swap(slot: "pulls", to: "hangs")] && stale.rejected == 10 && stale.unsupported == ["x"])
        let all = junk.relevant(
            to: "too long, climb first, crag on friday, only monday days, no dumbbell, too much, "
                + "drop inverted row, swap block pulls",
            context: context)
        #expect(all.edits.count == 5)  // crag, friday: whole-plan length, order and sets drop
        #expect(
            PlanAdvice(edits: [.swap(slot: "row", to: "hangs")], rejected: 0, unsupported: [])
                .relevant(to: "more max hangs please", context: context).edits.isEmpty)
        #expect(
            PlanAdvice(edits: [.swap(slot: "pulls", to: "hangs")], rejected: 0, unsupported: [])
                .relevant(to: "more max hangs please", context: context).edits.count == 1)
        #expect(Weekday.sunday.name == "Sunday" && Weekday.monday.short == "Mon")
    }
}
