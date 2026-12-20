import Foundation
import Testing

@testable import Domain

enum ResearchFixture {
    static let wristCurl = Exercise(
        id: "wrist-curl", name: "Eccentric wrist extension", regions: [.elbows], demand: .rehab, mode: .reps,
        variants: [Variant(equipment: ["dumbbell"], load: .weight), Variant(equipment: ["band"], load: .band)]
    )
    static let crystals = Exercise(
        id: "crystals", name: "Crystal healing", regions: [.elbows], demand: .rehab, mode: .timed)

    static func source(_ id: String, _ v: Verification = .resolved) -> Source {
        Source(id: id, title: id, authors: ["A"], year: 2020, kind: .opinion, peerReviewed: false, verification: v)
    }

    static func rx(_ id: Exercise.ID, sets: Int = 3, dose: Dose = .reps(15), rest: Duration = .seconds(60))
        -> Prescription
    {
        Prescription(exerciseID: id, sets: sets, dose: dose, load: .weight(2), rest: rest, targetRPE: RPE(6))
    }

    static var program: Program {
        Program(
            id: Fixture.id, goal: "Tennis elbow", exercises: [wristCurl, crystals],
            phases: [
                ProgramPhase(
                    name: "Loading", type: .base, weeks: 6, sessionsPerWeek: 7,
                    items: [rx("wrist-curl"), rx("crystals")]),
                ProgramPhase(name: "Woo", type: .base, weeks: 2, sessionsPerWeek: 1, items: [rx("crystals")]),
            ],
            claims: [
                Claim(
                    statement: "Eccentric loading helps", exerciseIDs: ["wrist-curl"], sourceIDs: ["rct"], grade: .high),
                Claim(statement: "Crystals heal", exerciseIDs: ["crystals"], sourceIDs: ["blog"], grade: .high),
            ],
            sources: [source("rct"), source("blog"), source("ghost", .mismatch)]
        )
    }

    static let request = ResearchRequest(goal: "Tennis elbow", experience: .new, ageBand: .adult)

    static let review = Review(
        sources: [
            SourceAssessment(sourceID: "rct", kind: .rct, peerReviewed: true, sampleSize: 60, credible: true),
            SourceAssessment(sourceID: "blog", kind: .opinion, peerReviewed: false, credible: false, note: "no data"),
        ],
        claimGrades: [.moderate, .high]
    )
}

struct ResearchGateTests {
    typealias F = ResearchFixture

    @Test func keepsOnlyWhatCredibleVerifiedSourcesSupport() throws {
        let result = try ResearchGate.apply(F.review, to: F.program, for: F.request)
        #expect(result.exercises.map(\.id) == ["wrist-curl"])
        #expect(result.phases.map(\.name) == ["Loading"])
        #expect(result.phases[0].items.map(\.exerciseID) == ["wrist-curl"])
        #expect(result.claims.map(\.statement) == ["Eccentric loading helps"])
        #expect(result.claims[0].grade == .moderate)
        #expect(result.sources.map(\.id) == ["rct"])
        #expect(result.sources[0].kind == .rct && result.sources[0].peerReviewed)
        #expect(result.grade(of: "wrist-curl") == .moderate)
    }

    @Test func firstAssessmentOfASourceWins() throws {
        var review = F.review
        review.sources.append(SourceAssessment(sourceID: "rct", kind: .opinion, peerReviewed: false, credible: false))
        #expect(try ResearchGate.apply(review, to: F.program, for: F.request).sources.map(\.id) == ["rct"])
    }

    @Test func rejectsWhenNothingSurvives() {
        let review = Review(sources: F.review.sources, claimGrades: [.unsupported, .high])
        #expect(throws: GateError.noSupportedExercises) {
            try ResearchGate.apply(review, to: F.program, for: F.request)
        }
    }

    @Test func rejectsReviewOfDifferentClaims() {
        let review = Review(sources: [], claimGrades: [.high])
        #expect(throws: GateError.reviewMismatch) { try ResearchGate.apply(review, to: F.program, for: F.request) }
    }

    @Test func rejectsDuplicateExercises() {
        var p = F.program
        p.exercises.append(F.wristCurl)
        #expect(throws: GateError.duplicateExercise("wrist-curl")) {
            try ResearchGate.apply(F.review, to: p, for: F.request)
        }
    }

    @Test(arguments: [(0, 1), (53, 1), (4, 0), (4, 8)])
    func rejectsOutOfRangePhases(weeks: Int, sessions: Int) {
        var p = F.program
        p.phases[0].weeks = weeks
        p.phases[0].sessionsPerWeek = sessions
        #expect(throws: GateError.invalidPhase("Loading")) { try ResearchGate.apply(F.review, to: p, for: F.request) }
    }

    @Test(arguments: [
        (F.rx("wrist-curl", sets: 0), "sets"), (F.rx("wrist-curl", sets: 21), "sets"),
        (F.rx("wrist-curl", rest: .seconds(-1)), "rest"), (F.rx("wrist-curl", rest: .seconds(901)), "rest"),
        (F.rx("wrist-curl", dose: .reps(0)), "dose"), (F.rx("wrist-curl", dose: .reps(101)), "dose"),
        (F.rx("wrist-curl", dose: .time(.zero)), "dose"), (F.rx("wrist-curl", dose: .time(.seconds(3601))), "dose"),
        (F.rx("unknown"), "unknown exercise"),
    ])
    func rejectsUnsafeDosing(_ item: Prescription, _ rule: String) {
        var p = F.program
        p.phases[0].items = [item]
        #expect(throws: GateError.invalidDose(item.exerciseID, rule)) {
            try ResearchGate.apply(F.review, to: p, for: F.request)
        }
    }

    @Test(arguments: [
        Load.addedKg(-61), .addedKg(61), .weight(-1), .weight(201), .edge(mm: 5, kg: 0), .edge(mm: 41, kg: 0),
        .edge(mm: 20, kg: 61), .edge(mm: 20, kg: -61), .edgeLift(mm: 5, kg: 20), .edgeLift(mm: 20, kg: -1),
        .edgeLift(mm: 20, kg: 151),
    ])
    func rejectsUnsafeLoads(_ load: Load) {
        var p = F.program
        p.phases[0].items[0].load = load
        #expect(throws: GateError.invalidDose("wrist-curl", "load")) {
            try ResearchGate.apply(F.review, to: p, for: F.request)
        }
    }

    @Test func fingerHangsCapAtSixtySeconds() throws {
        var p = F.program
        p.phases[0].items = [F.rx("wrist-curl", dose: .time(.seconds(61)))]
        p.phases[0].items[0].load = .edge(mm: 20, kg: 0)
        #expect(throws: GateError.invalidDose("wrist-curl", "load")) {
            try ResearchGate.apply(F.review, to: p, for: F.request)
        }
        p.phases[0].items[0].load = .edgeLift(mm: 20, kg: 20)
        #expect(throws: GateError.invalidDose("wrist-curl", "load")) {
            try ResearchGate.apply(F.review, to: p, for: F.request)
        }
        p.phases[0].items[0].load = .edge(mm: 20, kg: 0)
        p.phases[0].items[0].dose = .time(.seconds(10))
        #expect(try ResearchGate.apply(F.review, to: p, for: F.request).phases.count == 1)
        p.phases[0].items[0].load = .edgeLift(mm: 20, kg: 20)
        #expect(try ResearchGate.apply(F.review, to: p, for: F.request).phases.count == 1)
        p.phases[0].items[0].dose = .reps(5)
        #expect(try ResearchGate.apply(F.review, to: p, for: F.request).phases.count == 1)
        p.phases[0].items[0].load = .addedKg(10)
        #expect(try ResearchGate.apply(F.review, to: p, for: F.request).phases.count == 1)
        p.phases[0].items[0].load = .band
        #expect(try ResearchGate.apply(F.review, to: p, for: F.request).phases.count == 1)
    }

    @Test func rejectsDuplicateSources() {
        var p = F.program
        p.sources.append(F.source("rct"))
        #expect(throws: GateError.duplicateSource("rct")) { try ResearchGate.apply(F.review, to: p, for: F.request) }
    }

    @Test func rejectsTooManySources() {
        var p = F.program
        p.sources = (0...ResearchGate.maxSources).map { F.source("s\($0)") }
        #expect(throws: GateError.tooManySources) { try ResearchGate.apply(F.review, to: p, for: F.request) }
    }

    @Test func injuredRegionsOnlyTakeRehabOrMobilityWhateverTheModelSays() throws {
        var p = F.program
        p.exercises[0].demand = .strength
        p.claims[1].sourceIDs = ["rct"]
        var request = F.request
        request.conditions = [ConditionSummary(Condition(id: Fixture.id, region: .elbows, side: .right, pain: Pain(4)))]
        #expect(try ResearchGate.apply(F.review, to: p, for: request).exercises.map(\.id) == ["crystals"])
        p.exercises[0].demand = .mobility
        #expect(try ResearchGate.apply(F.review, to: p, for: request).exercises.count == 2)
    }

    @Test(arguments: [
        ("exercises", 41), ("phases", 13), ("items", 31), ("claims", 61), ("cues", 11), ("variants", 9), ("text", 1001),
    ])
    func oversizedProgramsAreRejected(_ part: String, _ n: Int) {
        var p = F.program
        let long = String(repeating: "x", count: n)
        switch part {
        case "exercises":
            p.exercises = (0..<n).map {
                var e = F.crystals; e.id = "e\($0)"; return e
            }
        case "phases": p.phases = Array(repeating: p.phases[0], count: n)
        case "items": p.phases[0].items = Array(repeating: p.phases[0].items[0], count: n)
        case "claims": p.claims = Array(repeating: p.claims[0], count: n)
        case "cues": p.exercises[0].cues = Array(repeating: "c", count: n)
        case "variants": p.exercises[0].variants = Array(repeating: .bodyweight, count: n)
        default: p.exercises[0].cues = [long]
        }
        #expect(throws: GateError.tooLarge(part)) { try ResearchGate.validate(p) }
    }

    @Test func longGoalAndNamesAreRejected() {
        var p = F.program
        p.goal = String(repeating: "g", count: 1001)
        #expect(throws: GateError.tooLarge("text")) { try ResearchGate.validate(p) }
        p = F.program
        p.claims[0].statement = String(repeating: "s", count: 1001)
        #expect(throws: GateError.tooLarge("text")) { try ResearchGate.validate(p) }
    }

    @Test func dropsExercisesContraindicatedByActiveConditions() throws {
        var p = F.program
        p.exercises[0].contraindications = [.elbows]
        p.claims[1].sourceIDs = ["rct"]
        let sore = Condition(id: Fixture.id, region: .elbows, side: .right, pain: Pain(4))
        var request = F.request
        request.conditions = [ConditionSummary(sore)]
        let result = try ResearchGate.apply(F.review, to: p, for: request)
        #expect(result.exercises.map(\.id) == ["crystals"])
        var healed = sore
        healed.phase = .healed
        request.conditions = [ConditionSummary(healed)]
        #expect(try ResearchGate.apply(F.review, to: p, for: request).exercises.count == 2)
    }

    @Test(arguments: [
        (SourceKind.systematicReview, EvidenceGrade.high), (.rct, .high), (.cohort, .low), (.caseSeries, .low),
        (.practitioner, .practitioner), (.opinion, .opinion),
    ])
    func gradeIsCappedBySourceKind(kind: SourceKind, cap: EvidenceGrade) throws {
        var review = F.review
        review.sources[0].kind = kind
        review.claimGrades = [.high, .high]
        #expect(try ResearchGate.apply(review, to: F.program, for: F.request).claims[0].grade == cap)
    }

    @Test func reviewerConfirmsPractitionerLinksOnly() throws {
        var p = F.program
        p.sources[0] = Source(
            id: "rct", title: "Lattice", authors: [], year: 2020, kind: .opinion,
            url: URL(string: "https://lattice.com"),
            peerReviewed: false
        )
        var review = F.review
        review.sources[0].kind = .practitioner
        let result = try ResearchGate.apply(review, to: p, for: F.request)
        #expect(result.sources[0].verification == .reviewed && result.grade(of: "wrist-curl") == .practitioner)
        review.sources[0].kind = .rct
        #expect(throws: GateError.noSupportedExercises) { try ResearchGate.apply(review, to: p, for: F.request) }
        p.sources[0].url = nil
        review.sources[0].kind = .practitioner
        #expect(throws: GateError.noSupportedExercises) { try ResearchGate.apply(review, to: p, for: F.request) }
    }

    @Test func acceptsTimedDose() throws {
        var p = F.program
        p.phases[0].items = [F.rx("wrist-curl", dose: .time(.seconds(45)))]
        #expect(try ResearchGate.apply(F.review, to: p, for: F.request).phases.count == 1)
    }
}

struct FakeResearcher: Researcher {
    let program: Program
    func research(_ request: ResearchRequest, progress: @escaping @Sendable (ResearchStep) -> Void) async throws
        -> Program
    {
        progress(.reading)
        return program
    }
}

final class Steps: @unchecked Sendable {
    var all: [ResearchStep] = []
    func add(_ step: ResearchStep) { all.append(step) }
}

struct FakeVerifier: SourceVerifier {
    let results: [Source.ID: Verification]
    func verify(_ source: Source) async -> Verification { results[source.id] ?? .unchecked }
}

struct ResearchRequestTests {
    @Test func deidentifiedRequestSendsHealthOnlyWhenOptedIn() {
        let profile = Profile(
            ageBand: .over40, experience: .advanced, days: [], minutesPerSession: 60, locations: [],
            weightKg: 70
        )
        var old = Condition(id: Fixture.id, region: .legs, side: .left, pain: Pain(2))
        old.phase = .healed
        let conditions = [Condition(id: Fixture.id, region: .elbows, side: .right, pain: Pain(4)), old]
        let shared = ResearchRequest.deidentified(
            goal: "g", profile: profile, conditions: conditions, equipment: ["band"], shareHealth: true
        )
        #expect(shared.conditions.map(\.region) == [.elbows] && shared.ageBand == .over40)
        #expect(shared.experience == .advanced && shared.equipment == ["band"])
        let withheld = ResearchRequest.deidentified(
            goal: "g", profile: profile, conditions: conditions, equipment: [], shareHealth: false
        )
        #expect(withheld.conditions.isEmpty)
    }

    @Test func requestKeepsOnlyConditionSummary() throws {
        let condition = Condition(id: Fixture.id, region: .elbows, side: .right, pain: Pain(4))
        let request = ResearchRequest(
            goal: "g", experience: .advanced, ageBand: .over40, conditions: [ConditionSummary(condition)]
        )
        #expect(request.equipment.isEmpty && request.conditions[0].pain == Pain(4))
        #expect(try Fixture.roundTrip(request) == request)
        #expect(!String(decoding: try JSONEncoder().encode(request), as: UTF8.self).contains("tennis"))
    }
}

actor Received {
    var program: Program?
    func set(_ p: Program) { program = p }
}

struct FakeReviewer: SourceReviewer {
    let review: Review
    var received = Received()
    func review(_ program: Program) async throws -> Review {
        await received.set(program)
        return review
    }
}

struct ResearchPipelineTests {
    typealias F = ResearchFixture

    @Test func verifiesReviewsAndGates() async throws {
        var program = F.program
        program.sources = program.sources.map {
            var s = $0; s.verification = .unchecked; return s
        }
        let reviewer = FakeReviewer(review: F.review)
        let pipeline = ResearchPipeline(
            researcher: FakeResearcher(program: program),
            verifier: FakeVerifier(results: ["rct": .resolved, "blog": .resolved]),
            reviewer: reviewer
        )
        let steps = Steps()
        let result = try await pipeline.research(
            ResearchRequest(goal: "Tennis elbow", experience: .new, ageBand: .adult), progress: steps.add)
        let n = program.sources.count
        #expect(steps.all == [.reading] + (0..<n).map { .checking(done: $0, of: n) } + [.reviewing])
        #expect(result.exercises.map(\.id) == ["wrist-curl"])
        let reviewed = try #require(await reviewer.received.program)
        #expect(reviewed.sources.filter { $0.verification == .unchecked }.map(\.id).allSatisfy { $0 == "ghost" })
    }

    @Test func retractedSourceRemovesItsClaims() async throws {
        let pipeline = ResearchPipeline(
            researcher: FakeResearcher(program: F.program),
            verifier: FakeVerifier(results: ["rct": .retracted, "blog": .resolved]),
            reviewer: FakeReviewer(review: F.review)
        )
        await #expect(throws: GateError.noSupportedExercises) {
            try await pipeline.run(ResearchRequest(goal: "g", experience: .new, ageBand: .adult))
        }
    }
}

struct GateSlotTests {
    static let source = Source(
        id: "s", title: "Trial", authors: ["A"], year: 2020, kind: .rct, peerReviewed: true, verification: .resolved)

    func program(alternatives: [Exercise.ID]) -> Program {
        let item = VarietyTests.item("a", or: alternatives)
        return Program(
            id: UUID(), goal: "g", exercises: ["a", "b", "c"].map { VarietyTests.exercise($0) },
            phases: [ProgramPhase(name: "A", type: .base, weeks: 1, sessionsPerWeek: 1, items: [item])],
            claims: [Claim(statement: "b and c work", exerciseIDs: ["b", "c"], sourceIDs: ["s"], grade: .moderate)],
            sources: [Self.source])
    }

    @Test func alternativesMustBeListedExercises() {
        #expect(throws: GateError.invalidDose("a", "unknown alternative")) {
            try ResearchGate.validate(program(alternatives: ["b", "ghost"]))
        }
        #expect(throws: Never.self) { try ResearchGate.validate(program(alternatives: ["b"])) }
    }

    @Test func anUnsupportedSlotFallsToASupportedAlternative() throws {
        let spared = try ResearchGate.spare(program(alternatives: ["b", "c"]), injured: [])
        #expect(spared.phases[0].items[0].exerciseID == "b" && spared.phases[0].items[0].alternatives == ["c"])
        #expect(try ResearchGate.spare(program(alternatives: []), injured: []).phases.isEmpty)
    }
}
