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
}
