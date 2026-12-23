import Foundation
import Testing

@testable import Domain

struct TriageTests {
    func goals(_ node: Triage) -> [String] {
        switch node {
        case .goal(let text): [text]
        case .describe: []
        case .ask(_, let answers): answers.flatMap { goals($0.next) }
        }
    }

    @Test func everyListedAreaAsksThenEndsAtAGoal() {
        for area in BodyArea.allCases where area != .other {
            guard case .ask(let question, let answers) = area.triage else { return #expect(Bool(false)) }
            #expect(!question.isEmpty && answers.count >= 2 && !area.title.isEmpty)
            #expect(goals(area.triage).allSatisfy { !$0.isEmpty })
        }
        #expect(
            BodyArea.allCases.map(\.region) == [
                .fingers, .wrists, .elbows, .shoulders, .neck, .core, .hips, .legs, .legs, nil,
            ])
        #expect(goals(BodyArea.elbow.triage).contains("Lateral elbow tendinopathy (tennis elbow)"))
        #expect(goals(BodyArea.wrist.triage).contains("Wrist pain after a healed distal radius fracture or plate"))
        #expect(!BodyArea.neck.sided && BodyArea.ankle.sided && BodyArea.other.title == "Somewhere else")
        #expect(BodyArea.ankle.title == "Foot and ankle" && BodyArea.knee.title == "Knee")
        #expect(BodyArea.allCases.allSatisfy { Array($0.redFlags.prefix(6)) == RedFlag.shared })
        #expect(BodyArea.wrist.redFlags.suffix(2) == [.thumbTenderAfterFall, .thumbWontMove])
        #expect(BodyArea.neck.redFlags.last == .clumsyHands && BodyArea.knee.redFlags.count == 6)
        #expect(BodyArea.other.triage == .describe("What is it, in a few words?"))
        #expect(BodyArea(region: .legs) == .knee && BodyArea(region: .wrists) == .wrist)
    }

    @Test func typedWordsThatReadAsAPainFindTheirArea() {
        #expect(BodyArea(painIn: "My partner's old wrist fracture, it has a plate") == .wrist)
        #expect(BodyArea(painIn: "Knees ache on stairs") == .knee)
        #expect(BodyArea(painIn: "Sore jaw") == .other)
        #expect(BodyArea(painIn: "Toes hurt in tight shoes") == .ankle)
        #expect(BodyArea(painIn: "Stronger wrists for slopers") == nil)
        #expect(BodyArea(painIn: "surf pop-ups") == nil)
        #expect(BodyArea(painIn: "Wide pinch with plates") == nil)
    }

    @Test func labelsReadAsPeopleSayThem() {
        #expect(PainImpact.allCases.map(\.title).allSatisfy { !$0.isEmpty })
        #expect(Set(RedFlag.allCases.map(\.title)).count == RedFlag.allCases.count)
        #expect(Set(SideGoal.allCases.map(\.title)).count == SideGoal.allCases.count)
        #expect(SideGoal.core.seed.hasPrefix("Core") && SideGoal.mobility.seed.hasPrefix("Mobility"))
        #expect(SideGoal.legs.seed.hasPrefix("Lower") && SideGoal.wrists.seed.hasPrefix("Wrist"))
        #expect(SideGoal.endurance.seed.hasPrefix("Aerobic"))
        let core = Program(id: UUID(), goal: SideGoal.core.seed, exercises: [], phases: [], claims: [], sources: [])
        #expect(SideGoal.core.isAvailable(in: [core]) && !SideGoal.legs.isAvailable(in: [core]))
    }

    @Test func anAilmentResolvesToItsGoalAndConditionByImpact() {
        let seed = Program(id: UUID(), goal: "Knee", exercises: [], phases: [], claims: [], sources: [])
        var k = 0
        let ids = (0..<6).map { _ in UUID() }
        func next() -> UUID {
            defer { k += 1 }
            return ids[k]
        }
        let now = Date(timeIntervalSinceReferenceDate: 50)
        let (limits, active) = Ailment(goal: "Knee", region: .legs, impact: .limits, redFlags: [.swelling])
            .resolve(in: [seed], makeID: next, now: now)
        #expect(limits.role == .rehab && limits.programID == seed.id)
        #expect(active?.isActive == true && active?.goalID == limits.id && active?.redFlags == [.swelling])
        #expect(active?.since == now && active?.region == .legs && active?.tissue == nil)
        let pulley = Ailment(goal: Triage.a2, region: .fingers, impact: .limits).resolve(
            in: [], makeID: UUID.init, now: now)
        #expect(pulley.1?.tissue == .pulley)
        let (care, quiet) = Ailment(goal: "Back", region: .core, impact: .chronic).resolve(
            in: [seed], makeID: next, now: now)
        #expect(care.role == .maintenance && care.programID == nil && quiet?.isDormant == true)
        let (better, none) = Ailment(goal: "Hip", region: .hips, impact: .improve).resolve(
            in: [], makeID: next, now: now)
        #expect(better.role == .maintenance && none == nil)
        let typed = Ailment(goal: "x", region: nil, impact: .chronic).resolve(in: [], makeID: UUID.init, now: now).1
        #expect(typed?.isDormant == true && typed?.region == nil)
        #expect(Ailment(goal: "x", region: nil, impact: .limits, redFlags: [.popHeard]).needsProfessional)
    }

    @Test func aChronicConditionLimitsOnlyWhileFlaring() {
        var c = Condition(id: UUID(), region: .legs, side: .both, pain: Pain(2), chronic: true)
        #expect(!c.isActive && c.isDormant)
        c.flaring = true
        #expect(c.isActive && !c.isDormant)
        c.phase = .healed
        #expect(!c.isActive)
        #expect(Condition(id: UUID(), region: .legs, side: .both, pain: Pain(2)).isActive)
    }
}
