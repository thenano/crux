import Foundation
import Testing

@testable import Domain

struct PlanAdviceTests {
    let context = PlanContext(
        slots: [.init(id: "hang", name: "Max hangs", alternatives: [("repeaters", "Repeaters")])],
        minuteChoices: [60, 90], minutes: 60, days: [.tuesday, .thursday], order: [.strength, .climbing],
        place: "Gym", equipment: ["hangboard", "dumbbell"], week: ["Tue: Max hangs, 60 min"], places: ["Gym", "Crag"],
        dayPlaces: [.thursday: "Crag", .tuesday: "Gym"])

    @Test func keepsOnlyEditsTheUserCouldMakeByHand() throws {
        let reply = """
            Sure! ```json
            {"edits": [
              {"op": "swap", "slot": "hang", "to": "repeaters"}, {"op": "swap", "slot": "hang", "to": "campus"},
              {"op": "remove", "slot": "hang"}, {"op": "remove", "slot": "rehab-slot"}, {"op": "remove"},
              {"op": "minutes", "minutes": 90}, {"op": "minutes", "minutes": 75},
              {"op": "days", "days": [6, 7, 9]}, {"op": "days", "days": [9]},
              {"op": "order", "order": ["climbing", "strength"]}, {"op": "order", "order": ["climbing"]},
              {"op": "lacks", "equipment": "dumbbell"}, {"op": "lacks", "equipment": "rope"},
              {"op": "delete-all"}, {"op": "minutes", "minutes": 90}
            ], "unsupported": ["weekends at the crag"]}
            ```
            """
        let advice = try PlanAdvice.decode(reply, context: context)
        #expect(
            advice.edits == [
                .swap(slot: "hang", to: "repeaters"), .remove(slot: "hang"), .minutes(90), .days([.saturday, .sunday]),
                .order([.climbing, .strength]),
            ])
        #expect(advice.rejected == 10 && advice.unsupported == ["weekends at the crag"])
        let capped = try PlanAdvice.decode(
            "{\"edits\": [{\"op\": \"lacks\", \"equipment\": \"dumbbell\"}]}", context: context)
        #expect(capped.edits == [.lacks("dumbbell")] && capped.unsupported.isEmpty)
        let places = try PlanAdvice.decode(
            """
            {"edits": [{"op": "place", "day": 2, "place": "Crag"}, {"op": "place", "day": 1, "place": "Crag"},
            {"op": "place", "day": 4, "place": "Barn"}, {"op": "place", "day": 9, "place": "Gym"}, {"op": "place"}]}
            """, context: context)
        #expect(places.edits == [.place(.tuesday, "Crag")] && places.rejected == 4)
        let unknown = try PlanAdvice.decode("{\"edits\": [{\"op\": \"delete-all\"}]}", context: context)
        #expect(unknown.edits.isEmpty && unknown.rejected == 1)
        let odd = try PlanAdvice.decode(
            #"{"edits": [{"op": "order", "order": ["yoga"]}, {"op": 3}, {"op": "minutes", "minutes": 90}]}"#,
            context: context)
        #expect(odd.edits == [.minutes(90)] && odd.rejected == 2)
        let prompt = PlanAdvice.prompt(feedback: "too long", context: context)
        #expect(prompt.hasPrefix(PlanAdvice.brief(context)) && prompt.hasSuffix("too long"))
    }

    @Test func refusesWhatItCannotRead() {
        #expect(throws: PlanAdvice.Failure.unreadable) { try PlanAdvice.decode("no json", context: context) }
        #expect(throws: PlanAdvice.Failure.unreadable) { try PlanAdvice.decode("{\"x\": 1}", context: context) }
        #expect(throws: PlanAdvice.Failure.tooLong) {
            try PlanAdvice.decode(String(repeating: "a", count: 20_001), context: context)
        }
    }

    @Test func thePromptCarriesThePlanAndTheWordsButNoRehab() {
        let prompt = PlanAdvice.prompt(feedback: "Tuesday is too long", context: context)
        #expect(
            prompt.contains("Tuesday is too long") && prompt.contains("hang: Max hangs; swaps: repeaters (Repeaters)"))
        #expect(prompt.contains("training days (ISO, Monday = 1): 2, 4") && prompt.contains("strength then climbing"))
        #expect(prompt.contains("Places: Gym, Crag; by day: 2: Gym, 4: Crag."))
        let bare = PlanContext(
            slots: [.init(id: "pull", name: "Pull-up", alternatives: [])], minuteChoices: [], minutes: 60, days: [],
            order: [], place: "", equipment: [], week: [])
        #expect(PlanAdvice.prompt(feedback: "", context: bare).contains("- pull: Pull-up\n"))
        #expect(PlanAdvice.prompt(feedback: "", context: bare).contains("This week:\n"))
        #expect(!prompt.contains("   ") && prompt.contains("<-2 to 2>"))
        let typed = PlanContext(
            slots: [], minuteChoices: [], minutes: 60, days: [], order: [], place: "", equipment: [], week: [],
            block: .powerEndurance)
        #expect(PlanAdvice.prompt(feedback: "", context: typed).contains("This week (a power endurance block):"))
    }

    @Test func appliesEachEditToTheSetup() {
        let home = Location(id: UUID(), name: "Home", equipment: ["dumbbell"])
        var s = Setup(
            profile: Profile(
                ageBand: .adult, experience: .intermediate, days: [.monday], minutesPerSession: 60,
                locations: [home]),
            goals: [], locationID: home.id, start: .now)
        for edit in [
            PlanEdit.remove(slot: "a"), .swap(slot: "b", to: "c"), .minutes(90), .days([.friday]),
            .order([.climbing, .strength]), .lacks("dumbbell"),
        ] {
            s.apply(edit)
        }
        #expect(s.removed == ["a"] && s.swaps == ["b": "c"] && s.profile.minutesPerSession == 90)
        #expect(s.profile.days == [.friday] && s.order == [.climbing, .strength] && s.location?.equipment == [])
    }

    @Test func aSlotIsKnownByWhatEachDayShows() throws {
        let walks = PlanContext(
            slots: [
                .init(
                    id: "traverse", name: "Easy traverse", alternatives: [],
                    shown: [
                        .monday: ("traverse", "Easy traverse"), .tuesday: ("walk", "Brisk walk"),
                        .friday: ("walk", "Brisk walk"),
                    ])
            ], minuteChoices: [60], minutes: 60, days: [.monday, .tuesday, .friday], order: [], place: "Gym",
            equipment: [],
            week: [])
        let prompt = PlanAdvice.prompt(feedback: "", context: walks)
        #expect(prompt.contains("- traverse: Easy traverse; shown as Brisk walk on 2; shown as Brisk walk on 5\n"))
        let remove = PlanAdvice(edits: [.remove(slot: "traverse")], rejected: 0, unsupported: [])
        #expect(remove.relevant(to: "Remove brisk walk", context: walks) == remove)
        #expect(!PlanAdvice.needsJudgement("no brisk walk on Tuesday", context: walks))
        let edits = { remove.scoped(to: $0, context: walks).edits }
        let everywhere = [PlanEdit.removeAs(slot: "traverse", "walk", Set(Weekday.allCases))]
        #expect(edits("Remove brisk walk") == everywhere && edits("Remove brisk walk from all days") == everywhere)
        let days = PlanAdvice(
            edits: [.removeOn(slot: "traverse", [.monday, .tuesday, .friday])], rejected: 0, unsupported: [])
        #expect(days.scoped(to: "remove brisk walk from all days", context: walks).edits == everywhere)
        #expect(
            days.scoped(to: "no brisk walk Monday, Tuesday, Friday", context: walks).edits == [
                .removeAs(slot: "traverse", "walk", [.monday, .tuesday, .friday])
            ])
        #expect(walks.allows(everywhere[0]))
        #expect(edits("Remove easy traverse and brisk walk") == remove.edits && edits("drop cardio") == remove.edits)
        let other = PlanAdvice(edits: [.minutes(60), .remove(slot: "x")], rejected: 0, unsupported: [])
        #expect(other.scoped(to: "brisk walk", context: walks) == other)
        let echoed = try PlanAdvice.decode(
            "{\"edits\": [], \"unsupported\": [\"<anything else>\", \"yoga\"]}", context: walks)
        #expect(echoed.unsupported == ["yoga"])
    }

    @Test func scopedEditsKeepTrainingDaysOnly() throws {
        let advice = try PlanAdvice.decode(
            """
            {"edits": [{"op": "remove", "slot": "hang", "on": [4]},
            {"op": "swap", "slot": "hang", "to": "repeaters", "on": [2, 4]},
            {"op": "remove", "slot": "hang", "on": [6]}, {"op": "remove", "slot": "hang", "on": []},
            {"op": "swap", "slot": "hang", "to": "campus", "on": [2]}, {"op": "remove", "on": [2]},
            {"op": "swap", "slot": "hang", "on": [2]}]}
            """, context: context)
        #expect(
            advice.edits == [
                .removeOn(slot: "hang", [.thursday]),
                .swapOn(slot: "hang", to: "repeaters", [.tuesday, .thursday]),
            ])
        #expect(advice.rejected == 5)
        let scoped = PlanAdvice(
            edits: [
                .removeOn(slot: "hang", [.tuesday]),
                .swapOn(slot: "hang", to: "repeaters", [.tuesday]),
            ],
            rejected: 0, unsupported: [])
        #expect(scoped.relevant(to: "max hangs on tuesday", context: context).edits == scoped.edits)
        #expect(
            scoped.relevant(to: "I don't like max hangs", context: context).edits == [
                .remove(slot: "hang"), .swap(slot: "hang", to: "repeaters"),
            ])
        #expect(scoped.relevant(to: "something else", context: context).edits.isEmpty)
        let whole = PlanAdvice(
            edits: [.minutes(90), .order([.climbing, .strength]), .sets(1)], rejected: 0, unsupported: [])
        #expect(whole.relevant(to: "crag days too long, climb first, too much", context: context).edits.isEmpty)
        #expect(whole.relevant(to: "too long, climb first, too much", context: context).edits.count == 3)
        #expect(PlanAdvice.needsJudgement("Crag warm-ups are too long", context: context))
        #expect(PlanAdvice.needsJudgement("my weekend sessions drag", context: context))
        #expect(PlanAdvice.needsJudgement("Gym days are long", context: context))
        #expect(!PlanAdvice.needsJudgement("no max hangs on crag days", context: context))
        #expect(!PlanAdvice.needsJudgement("Repeaters on Tuesday please", context: context))
        #expect(!PlanAdvice.needsJudgement("sessions are too long", context: context))
        let sessions = PlanContext(
            slots: [], minuteChoices: [60], minutes: 60, days: [.saturday], order: [.strength], place: "Crag",
            equipment: [], week: [], sessions: ["6 Sat (crag: warm-up only) strength: hips"])
        let prompt = PlanAdvice.prompt(feedback: "crag warm-ups too long", context: sessions)
        #expect(prompt.contains("6 Sat (crag: warm-up only) strength: hips") && prompt.contains("\"on\""))
    }
}
