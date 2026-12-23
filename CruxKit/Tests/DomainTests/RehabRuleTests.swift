import Foundation
import Testing

@testable import Domain

struct RehabRuleTests {
    let rule = RehabRule()

    func condition(_ phase: RehabPhase = .loading, tissue: Tissue? = nil, pop: Bool = false) -> Condition {
        var c = Condition(
            id: UUID(), region: .elbows, side: .left, pain: Pain(3), redFlags: pop ? [.popHeard] : [], phase: phase)
        c.tissue = tissue
        return c
    }

    func advise(
        _ c: Condition, _ sessions: [Int?], _ followUps: [Trend] = [], days: Int = 60, worse: Int = 0
    ) -> RehabAdvice? {
        rule.advise(c, sessions: sessions, followUps: followUps, days: days, recentWorse: worse)
    }

    @Test func tendonAdvancesOnCleanSessionsPastItsFloor() {
        let c = condition()
        #expect(advise(c, []) == nil)
        #expect(advise(c, [3, 3, 3], [.better]) == .advance)
        #expect(advise(c, [2, 2, 2]) == .advance)
        #expect(advise(c, [3, 3, 3]) == nil)
        #expect(advise(c, [2, 2]) == nil)
        #expect(advise(c, [2, 2, 2], days: 20) == nil)
        #expect(advise(c, [2, 2, 2], [.worse, .better]) == nil)
        #expect(advise(c, [2, 2, 4]) == nil)
    }

    @Test func anOldWorseStopsBlockingAfterThreeAnswers() {
        #expect(advise(condition(), [2, 2, 2], [.worse, .better, .same]) == nil)
        #expect(advise(condition(), [2, 2, 2], [.worse, .better, .same, .same]) == .advance)
    }

    @Test func unratedSessionsDontCountTowardsMovingOn() {
        #expect(advise(condition(), [nil, nil, nil], [.better]) == nil)
        #expect(advise(condition(), [2, 2, nil]) == nil)
        #expect(advise(condition(), [2, 2, 2, nil]) == nil)
        #expect(advise(condition(), [2, 2, nil, 2]) == .advance)
        #expect(advise(condition(tissue: .pulley), [0, 0, nil]) == nil)
        #expect(advise(condition(), [nil], [.worse, .worse]) == .stepBack)
    }

    @Test func tendonStepsBackOrRefers() {
        #expect(advise(condition(), [2, 6]) == .stepBack)
        #expect(advise(condition(), [2, 2], [.worse, .worse]) == .stepBack)
        #expect(advise(condition(.acute), [7]) == .clinician)
        #expect(advise(condition(), [2], worse: 3) == .clinician)
    }

    @Test func pulleyIsStricter() {
        let c = condition(.protected, tissue: .pulley)
        #expect(advise(c, [1, 1, 1]) == .advance)
        #expect(advise(c, [1, 1, 2]) == nil)
        #expect(advise(c, [1, 4]) == .stepBack)
        #expect(advise(c, [1], [.worse]) == .stepBack)
        #expect(advise(condition(.acute, tissue: .pulley), [4]) == nil)
        #expect(advise(c, [6]) == .clinician)
        #expect(advise(c, [1], [.worse, .worse]) == .clinician)
        #expect(advise(c, [0, 0, 0], days: 17) == nil)
    }

    @Test func chronicAndHealedDontProgress() {
        var chronic = condition()
        chronic.chronic = true
        chronic.flaring = true
        #expect(advise(chronic, [2, 2, 2]) == nil)
        #expect(advise(condition(.healed), [2, 2, 2]) == nil)
    }

    @Test func floorsByTissueAndGrade() {
        let floors = RehabPhase.allCases.map { RehabRule.floor($0, tissue: .tendon, popped: false) }
        #expect(floors == [3, 7, 21, 21, 21])
        #expect(RehabRule.floor(.acute, tissue: .pulley, popped: true) == 14)
        #expect(RehabRule.floor(.acute, tissue: .pulley, popped: false) == 10)
        #expect(RehabRule.floor(.protected, tissue: .pulley, popped: true) == 14)
        #expect(RehabRule.floor(.loading, tissue: .pulley, popped: true) == 28)
        #expect(RehabRule.floor(.loading, tissue: .pulley, popped: false) == 14)
        #expect(RehabPhase.acute.previous == .acute && RehabPhase.loading.previous == .protected)
    }

    /// A locked-up back whose research labelled its exercise "pull", or a rib strain with no area at all.
    @Test(arguments: [Region.core, nil]) func anInjurysOwnProgramCountsWhateverItsLabels(region: Region?) {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let program = UUID()
        let goal = Goal(id: UUID(), text: "locked back", role: .rehab, programID: program)
        let c = Condition(id: UUID(), region: region, side: .both, pain: Pain(0), goalID: goal.id, since: start)
        var s = Setup(
            profile: Profile(
                ageBand: .adult, experience: .intermediate, days: [.monday], minutesPerSession: 60, locations: []),
            goals: [goal], locationID: nil, start: start, conditions: [c])
        let row = Exercise(id: "row", name: "Row", regions: [.pull], demand: .rehab, mode: .reps)
        let ex = ["row": row]
        let members = [program: Set(["row"])]
        func log(_ day: Double, pain: Int) -> SessionLog {
            SessionLog(
                id: UUID(), sessionID: UUID(), date: start.addingTimeInterval(day * 86_400),
                sets: [SetLog(exerciseID: "row", load: .bodyweight, dose: .reps(10), pain: Pain(pain))])
        }
        let logs = [log(1, pain: 1), log(3, pain: 0), log(5, pain: 0)]
        let now = start.addingTimeInterval(6 * 86_400)
        #expect(s.rehabExercises(in: ex).isEmpty && s.rehabExercises(in: ex, members: members) == ["row"])
        #expect(s.followUpsDue(in: logs, exercises: ex, members: members, now: now) == [c])
        #expect(s.rehabAdvice(in: logs, exercises: ex, members: members, now: now).map(\.advice) == [.advance])
        let newPain = s.newPains(in: [log(1, pain: 5)], exercises: ex, members: members)
        #expect(newPain == (region == nil ? [] : [.pull]))
        s.heal(c.id, now: now)
        #expect(s.conditions[0].phase == .healed && s.goals[0].role == .maintenance && !s.limited)
        s.heal(UUID(), now: now)
        s.goals = []
        s.heal(c.id, now: now)
        #expect(s.conditions[0].phase == .healed)
    }

    @Test func setupTracksFollowUpsAndPhaseAnswers() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var c = condition(.protected)
        c.since = start
        var s = Setup(
            profile: Profile(
                ageBand: .adult, experience: .intermediate, days: [.monday], minutesPerSession: 60,
                locations: []),
            goals: [], locationID: nil, start: start, conditions: [c])
        let curl = Exercise(id: "curl", name: "Curl", regions: [.elbows], demand: .rehab, mode: .reps)
        let squat = Exercise(id: "squat", name: "Squat", regions: [.legs], demand: .strength, mode: .reps)
        let ex = ["curl": curl, "squat": squat]
        func log(_ day: Double, pain: Int) -> SessionLog {
            SessionLog(
                id: UUID(), sessionID: UUID(), date: start.addingTimeInterval(day * 86_400),
                sets: [
                    SetLog(exerciseID: "curl", load: .bodyweight, dose: .reps(10), pain: Pain(pain)),
                    SetLog(exerciseID: "squat", load: .bodyweight, dose: .reps(10), pain: Pain(9)),
                ])
        }
        let logs = [log(2, pain: 1), log(4, pain: 2), log(6, pain: 1)]
        #expect(s.rehabExercises(in: ex) == ["curl"])
        let now = start.addingTimeInterval(10 * 86_400)
        #expect(s.followUpsDue(in: [logs[2]], exercises: ex, now: start.addingTimeInterval(6.2 * 86_400)).isEmpty)
        #expect(s.followUpDue(in: logs, exercises: ex) == logs[0].date.addingTimeInterval(12 * 3_600))
        #expect(s.followUpsDue(in: logs, exercises: ex, now: now).map(\.id) == [c.id])
        s.followUp(c.id, .better, now: now)
        #expect(s.followUpsDue(in: logs, exercises: ex, now: now).isEmpty)
        #expect(s.followUpDue(in: logs, exercises: ex) == nil)
        #expect(
            Setup(profile: s.profile, goals: [], locationID: nil, start: start).followUpDue(in: logs, exercises: ex)
                == nil)
        let advice = s.rehabAdvice(in: logs, exercises: ex, now: now)
        #expect(advice.map(\.advice) == [.advance])
        s.answer(c.id, .advance, apply: false, now: now)
        #expect(s.rehabAdvice(in: logs, exercises: ex, now: now).isEmpty && s.conditions[0].phase == .protected)
        s.answer(c.id, .advance, apply: true, now: now)
        #expect(s.conditions[0].phase == .loading && s.conditions[0].phaseStart == now)
        #expect(s.conditions[0].followUps == [])
        s.answer(c.id, .stepBack, apply: true, now: now)
        #expect(s.conditions[0].phase == .protected)
        s.answer(c.id, .clinician, apply: true, now: now)
        #expect(s.conditions[0].phase == .protected)
        s.followUp(c.id, .worse, now: now)
        s.followUp(c.id, .worse, now: now)
        let other = SessionLog(
            id: UUID(), sessionID: UUID(), date: now.addingTimeInterval(60),
            sets: [SetLog(exerciseID: "curl", load: .bodyweight, dose: .reps(10))])
        let legs = SessionLog(
            id: UUID(), sessionID: UUID(), date: now.addingTimeInterval(120),
            sets: [SetLog(exerciseID: "squat", load: .bodyweight, dose: .reps(10))])
        #expect(s.rehabAdvice(in: [other, legs], exercises: ex, now: now).map(\.advice) == [.stepBack])
        s.followUp(UUID(), .worse, now: now)
        s.answer(UUID(), .advance, apply: true, now: now)
        #expect(s.conditions[0].followUps?.count == 2)
    }
}
