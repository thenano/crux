import Foundation
import Testing

@testable import Domain

struct ProgramTests {
    func source(_ id: String, _ verification: Verification) -> Source {
        Source(
            id: id, title: id, authors: ["A"], year: 2020, kind: .rct, peerReviewed: true, verification: verification)
    }

    func program(sources: [Source], claims: [Claim]) -> Program {
        let phase = ProgramPhase(
            name: "Loading", type: .base, weeks: 4, sessionsPerWeek: 3, items: [Fixture.prescription])
        return Program(
            id: Fixture.id, goal: "Tennis elbow", exercises: [Fixture.maxHang], phases: [phase], claims: claims,
            sources: sources
        )
    }

    @Test func gradeIsBestClaimWithAVerifiedSource() {
        let p = program(
            sources: [source("ok", .resolved), source("fake", .mismatch), source("old", .retracted)],
            claims: [
                Claim(statement: "a", exerciseIDs: ["max-hang"], sourceIDs: ["ok"], grade: .moderate),
                Claim(statement: "b", exerciseIDs: ["max-hang"], sourceIDs: ["fake", "old"], grade: .high),
                Claim(statement: "c", exerciseIDs: ["push-up"], sourceIDs: ["ok"], grade: .high),
            ]
        )
        #expect(p.grade(of: "max-hang") == .moderate)
        #expect(p.grade(of: "push-up") == .high)
        #expect(p.grade(of: "other") == .unsupported)
    }

    @Test func uncheckedSourcesDontCount() {
        let p = program(
            sources: [source("s", .unchecked)],
            claims: [Claim(statement: "a", exerciseIDs: ["max-hang"], sourceIDs: ["s"], grade: .high)]
        )
        #expect(p.grade(of: "max-hang") == .unsupported)
    }

    @Test func roundTrips() throws {
        let s = Source(
            id: "s", title: "T", authors: [], year: 2017, kind: .practitioner, doi: "10.1/x",
            url: URL(string: "https://example.com"), peerReviewed: false
        )
        #expect(s.verification == .unchecked && !s.counts)
        let p = program(sources: [s], claims: [])
        #expect(p.phases[0].exitCriteria == nil)
        #expect(try Fixture.roundTrip(p) == p)
    }

    @Test func sharedClaimsCannotLiftEachExerciseFully() {
        let p = program(
            sources: [source("ok", .resolved)],
            claims: [
                Claim(statement: "pair", exerciseIDs: ["a", "b"], sourceIDs: ["ok"], grade: .high),
                Claim(statement: "broad", exerciseIDs: ["c", "d", "e"], sourceIDs: ["ok"], grade: .high),
                Claim(statement: "own", exerciseIDs: ["e"], sourceIDs: ["ok"], grade: .high),
                Claim(statement: "weak pair", exerciseIDs: ["f", "g"], sourceIDs: ["ok"], grade: .opinion),
            ]
        )
        #expect(p.grade(of: "a") == .moderate)
        #expect(p.grade(of: "c") == .low)
        #expect(p.grade(of: "e") == .high)
        #expect(p.grade(of: "f") == .opinion)
    }

    @Test func gradesOrder() {
        #expect(EvidenceGrade.practitioner < .low && EvidenceGrade.unsupported < .opinion)
    }
}
