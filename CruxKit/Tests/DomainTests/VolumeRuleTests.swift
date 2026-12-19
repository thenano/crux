import Foundation
import Testing

@testable import Domain

struct VolumeRuleTests {
    let start = Date(timeIntervalSinceReferenceDate: 0)

    func logs(_ answers: [VolumeFeel?]) -> [SessionLog] {
        answers.enumerated().map {
            SessionLog(
                id: UUID(), sessionID: UUID(), date: start.addingTimeInterval(Double($0.offset + 1) * 86_400),
                volume: $0.element)
        }
    }

    @Test func twoMatchingAnswersInARowSuggestAStep() {
        let rule = VolumeRule()
        #expect(rule.suggest(logs([.tooMuch]), since: start, offset: 0) == nil)
        #expect(rule.suggest(logs([.tooMuch, .right]), since: start, offset: 0) == nil)
        #expect(rule.suggest(logs([.tooMuch, nil, .tooMuch]), since: start, offset: 0) == .sets(-1))
        #expect(rule.suggest(logs([.more, .more]), since: start, offset: 1) == .sets(2))
        #expect(rule.suggest(logs([.more, .more]), since: start, offset: 2) == nil)
        #expect(rule.suggest(logs([.tooMuch, .tooMuch]), since: start, offset: -2) == nil)
        #expect(rule.suggest(logs([.right, .right]), since: start, offset: 0) == nil)
        #expect(rule.suggest(logs([.more, .more]), since: start.addingTimeInterval(86_400), offset: 0) == nil)
        #expect(VolumeRule.sets(1, offset: -2) == 1 && VolumeRule.sets(3, offset: 1) == 4)
    }

    @Test func theEditIsGatedAndKeptInTheSetup() throws {
        var s = Setup(
            profile: Profile(
                ageBand: .adult, experience: .intermediate, grades: [], days: [.monday], minutesPerSession: 60,
                locations: []),
            goals: [], locationID: nil, start: start)
        let context = PlanContext(
            slots: [], minuteChoices: [], minutes: 60, days: [], order: [], place: "Home", equipment: [], week: [])
        #expect(context.allows(.sets(-2)) && !context.allows(.sets(3)) && !context.allows(.sets(Int.min)))
        s.apply(.sets(-1))
        s.volumeAsked = start
        let back = try JSONDecoder().decode(Setup.self, from: JSONEncoder().encode(s))
        #expect(back.sets == -1 && back.volumeAsked == start)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
        json["sets"] = nil
        json["volumeAsked"] = nil
        json["readiness"] = nil
        let old = try JSONDecoder().decode(Setup.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(old.sets == 0 && old.volumeAsked == .distantPast && old.readiness.isEmpty)
    }
}
