import Foundation
import Testing

@testable import Domain

struct RuleAdvisorTests {
    let context = PlanContext(
        slots: [.init(id: "hang", name: "Max hangs", alternatives: [])],
        minuteChoices: [45, 60, 90], minutes: 60, days: [.tuesday], order: [.strength, .climbing], place: "Gym",
        equipment: ["campus-board", "dumbbell"], week: [], sets: 0)

    func advise(_ text: String) -> [PlanEdit] { RuleAdvisor().advise(text, context: context) }

    @Test func readsCommonAsks() {
        #expect(advise("Can I climb first?") == [.order([.climbing, .strength])])
        #expect(advise("strength first") == [.order([.strength, .climbing])])
        #expect(advise("Sessions are too long") == [.minutes(45)])
        #expect(advise("I have more time now") == [.minutes(90)])
        #expect(advise("This is too much") == [.sets(-1)] && advise("way too easy") == [.sets(1)])
        #expect(advise("No campus board at my gym") == [.lacks("campus-board")])
        #expect(advise("I don’t like max hangs") == [.remove(slot: "hang")])
        #expect(advise("Tuesday feels off").isEmpty)
    }

    @Test func gatedAndDeduplicated() {
        let edge = PlanContext(
            slots: [], minuteChoices: [60], minutes: 60, days: [], order: [], place: "Home", equipment: [], week: [],
            sets: 2)
        #expect(RuleAdvisor().advise("too long, more time, too easy, more sets", context: edge).isEmpty)
        #expect(advise("too much, fewer sets") == [.sets(-1)])
    }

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
        #expect(all.edits.count == 8)
        #expect(
            PlanAdvice(edits: [.swap(slot: "row", to: "hangs")], rejected: 0, unsupported: [])
                .relevant(to: "more max hangs please", context: context).edits.isEmpty)
        #expect(
            PlanAdvice(edits: [.swap(slot: "pulls", to: "hangs")], rejected: 0, unsupported: [])
                .relevant(to: "more max hangs please", context: context).edits.count == 1)
        #expect(DayName.long(.sunday) == "Sunday" && DayName.long(.monday) == "Monday")
    }
}
