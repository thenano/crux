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
                ProgramPhase(name: "Loading", weeks: 6, sessionsPerWeek: 7, items: [rx("wrist-curl"), rx("crystals")]),
                ProgramPhase(name: "Woo", weeks: 2, sessionsPerWeek: 1, items: [rx("crystals")]),
            ],
            claims: [
                Claim(
                    statement: "Eccentric loading helps", exerciseIDs: ["wrist-curl"], sourceIDs: ["rct"], grade: .high),
                Claim(statement: "Crystals heal", exerciseIDs: ["crystals"], sourceIDs: ["blog"], grade: .high),
            ],
            sources: [source("rct"), source("blog"), source("ghost", .mismatch)]
        )
    }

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
        let result = try ResearchGate.apply(F.review, to: F.program)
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
        #expect(try ResearchGate.apply(review, to: F.program).sources.map(\.id) == ["rct"])
    }

    @Test func rejectsWhenNothingSurvives() {
        let review = Review(sources: F.review.sources, claimGrades: [.unsupported, .high])
        #expect(throws: GateError.noSupportedExercises) { try ResearchGate.apply(review, to: F.program) }
    }

    @Test func rejectsReviewOfDifferentClaims() {
        let review = Review(sources: [], claimGrades: [.high])
        #expect(throws: GateError.reviewMismatch) { try ResearchGate.apply(review, to: F.program) }
    }

    @Test func rejectsDuplicateExercises() {
        var p = F.program
        p.exercises.append(F.wristCurl)
        #expect(throws: GateError.duplicateExercise("wrist-curl")) { try ResearchGate.apply(F.review, to: p) }
    }

    @Test(arguments: [(0, 1), (53, 1), (4, 0), (4, 8)])
    func rejectsOutOfRangePhases(weeks: Int, sessions: Int) {
        var p = F.program
        p.phases[0].weeks = weeks
        p.phases[0].sessionsPerWeek = sessions
        #expect(throws: GateError.invalidPhase("Loading")) { try ResearchGate.apply(F.review, to: p) }
    }

    @Test(arguments: [
        F.rx("wrist-curl", sets: 0), F.rx("wrist-curl", sets: 21), F.rx("wrist-curl", rest: .seconds(-1)),
        F.rx("wrist-curl", rest: .seconds(901)), F.rx("wrist-curl", dose: .reps(0)),
        F.rx("wrist-curl", dose: .reps(101)), F.rx("wrist-curl", dose: .time(.zero)),
        F.rx("wrist-curl", dose: .time(.seconds(3601))), F.rx("unknown"),
    ])
    func rejectsUnsafeDosing(_ item: Prescription) {
        var p = F.program
        p.phases[0].items = [item]
        #expect(throws: GateError.invalidDose(item.exerciseID)) { try ResearchGate.apply(F.review, to: p) }
    }

    @Test func acceptsTimedDose() throws {
        var p = F.program
        p.phases[0].items = [F.rx("wrist-curl", dose: .time(.seconds(45)))]
        #expect(try ResearchGate.apply(F.review, to: p).phases.count == 1)
    }

    @Test func requestKeepsOnlyConditionSummary() throws {
        let condition = Condition(id: Fixture.id, region: .elbows, side: .right, pain: Pain(4), mechanism: "tennis")
        let request = ResearchRequest(
            goal: "g", experience: .advanced, ageBand: .over40, conditions: [ConditionSummary(condition)]
        )
        #expect(request.equipment.isEmpty && request.conditions[0].pain == Pain(4))
        #expect(try Fixture.roundTrip(request) == request)
        #expect(!String(decoding: try JSONEncoder().encode(request), as: UTF8.self).contains("tennis"))
    }
}

struct FakeResearcher: Researcher {
    let program: Program
    func research(_ request: ResearchRequest) async throws -> Program { program }
}

struct FakeVerifier: SourceVerifier {
    let results: [Source.ID: Verification]
    func verify(_ source: Source) async -> Verification { results[source.id] ?? .unchecked }
}

struct FakeReviewer: SourceReviewer {
    let review: Review
    func review(_ program: Program) async throws -> Review {
        #expect(program.sources.allSatisfy { $0.verification != .unchecked || $0.id == "ghost" })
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
        let pipeline = ResearchPipeline(
            researcher: FakeResearcher(program: program),
            verifier: FakeVerifier(results: ["rct": .resolved, "blog": .resolved]),
            reviewer: FakeReviewer(review: F.review)
        )
        let result = try await pipeline.run(ResearchRequest(goal: "Tennis elbow", experience: .new, ageBand: .adult))
        #expect(result.exercises.map(\.id) == ["wrist-curl"])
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
