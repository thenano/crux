import Foundation
import Testing

@testable import Domain

struct ModelTests {
    @Test func conditionPhasesAdvanceAndStopAtHealed() {
        #expect(RehabPhase.acute.next == .protected)
        #expect(RehabPhase.healed.next == .healed)
        #expect(RehabPhase.loading < .returning)
    }

    @Test func conditionFlags() throws {
        var c = Condition(id: Fixture.id, region: .fingers, side: .left, pain: Pain(4))
        #expect(!c.needsProfessional && c.isActive && c.mechanism == nil)
        c.redFlags = [.popHeard]
        c.phase = .healed
        #expect(c.needsProfessional && !c.isActive)
        #expect(try Fixture.roundTrip(c) == c)
    }

    @Test func profileDefaultsOptInsOff() throws {
        let p = Profile(
            ageBand: .adult, experience: .intermediate, grades: [], days: [.monday], minutesPerSession: 90,
            locations: []
        )
        #expect(p.weightKg == nil && !p.tracksCycle)
        #expect(try Fixture.roundTrip(p) == p)
    }

    @Test func goalRoundTrips() throws {
        let g = Goal(id: Fixture.id, text: "Send 7b+", role: .primary)
        #expect(g.targetDate == nil && g.programID == nil)
        #expect(GoalRole.allCases.sorted() == [.rehab, .primary, .secondary, .maintenance, .accessory])
        #expect(try Fixture.roundTrip(g) == g)
    }

    @Test func regionsSortInDeclarationOrder() {
        #expect(Region.allCases.reversed().sorted() == Region.allCases && Region.fingers < .legs)
    }

    @Test func planFlattensWeeks() throws {
        let session = Session(id: Fixture.id, day: .tuesday, items: [Fixture.prescription])
        let week = Week(sessions: [session])
        let plan = Plan(
            start: .distantPast,
            blocks: [
                Block(name: "Strength", type: .base, weeks: [week, week, week]),
                Block(name: "Deload", type: .base, deload: true, weeks: [week]),
            ]
        )
        #expect(plan.weeks.count == 4)
        #expect(try Fixture.roundTrip(plan) == plan)
    }

    @Test func logsRoundTrip() throws {
        let set = SetLog(exerciseID: "max-hang", load: .edge(mm: 20, kg: 0), dose: .reps(5))
        #expect(set.side == .both && set.rpe == nil && set.pain == nil && !set.skipped)
        let log = SessionLog(id: Fixture.id, sessionID: Fixture.id, date: .distantPast, sets: [set])
        #expect(log.rpe == nil && log.enjoyment == nil && log.volume == nil && log.note == nil)
        #expect(try Fixture.roundTrip(log) == log)
    }

    @Test func feedbackRoundTrips() throws {
        let event = FeedbackEvent.pain(.elbows, .right, Pain(3))
        #expect(try Fixture.roundTrip(event) == event)
    }
}
