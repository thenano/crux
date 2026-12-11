import Domain
import Foundation
import Testing

@testable import Platform

struct ClaudeResearchTests {
    static let id = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let request = ResearchRequest(goal: "Tennis elbow", experience: .intermediate, ageBand: .adult, equipment: ["band"])

    @Test func researcherMapsDraftIntoProgram() async throws {
        let http = FakeHTTP([(200, AIFixture.response(AIFixture.programJSON))])
        let researcher = ClaudeResearcher(client: AnthropicClient(http: http, apiKey: "k")) { Self.id }
        let p = try await researcher.research(request)
        #expect(p.id == Self.id && p.goal == "Tennis elbow")
        let ext = p.exercises[0]
        #expect(ext.variants.map(\.equipment) == [["dumbbell"], ["resistance-band"]])
        #expect(ext.sided && ext.media?.absoluteString == "https://example.com/v")
        #expect(p.exercises[1].media == nil)
        #expect(p.phases[0].items[0].load == .weight(2) && p.phases[0].items[0].dose == .reps(15))
        #expect(p.phases[0].items[1].load == .edge(mm: 20, kg: 0) && p.phases[0].items[1].dose == .time(.seconds(10)))
        #expect(p.phases[0].exitCriteria == "Pain ≤ 2/10" && p.phases[0].sessionsPerWeek == 7)
        #expect(p.claims[0].grade == .unsupported && p.sources[0].verification == .unchecked)
        #expect(p.sources[0].doi == "10.1/x" && p.sources[0].url == nil)
        let prompt = try JSONDecoder().decode(JSONValue.self, from: http.requests[0].httpBody!)["messages"]?.array?[0]
        #expect(prompt?["content"]?.string?.contains(#""goal":"Tennis elbow""#) == true)
    }

    @Test func defaultIDsAreRandom() async throws {
        let http = FakeHTTP([(200, AIFixture.response(AIFixture.programJSON))])
        #expect(
            try await ClaudeResearcher(client: AnthropicClient(http: http, apiKey: "k")).research(request).id != Self.id
        )
    }

    @Test func reviewerMapsGradesAndSeesOnlyClaimsAndSources() async throws {
        let http = FakeHTTP([(200, AIFixture.response(AIFixture.reviewJSON))])
        let program = try Handoff.program(fromPasted: AIFixture.programJSON, id: Self.id)
        let review = try await ClaudeReviewer(client: AnthropicClient(http: http, apiKey: "k")).review(program)
        #expect(review.claimGrades == [.moderate, .unsupported])
        #expect(review.sources[0].credible && review.sources[0].kind == .systematicReview)
        let prompt =
            try JSONDecoder().decode(JSONValue.self, from: http.requests[0].httpBody!)["messages"]?.array?[0][
                "content"]?.string ?? ""
        #expect(prompt.contains("1. Eccentric loading reduces pain [cullinane-2014]"))
        #expect(prompt.contains("Cullinane FL (2014)") && prompt.contains("doi: 10.1/x, url: none"))
    }

    @Test func handoffRoundTrip() throws {
        let prompt = try Handoff.researchPrompt(request)
        #expect(prompt.contains(Prompts.research) && prompt.contains(Schemas.program))
        let pasted = "Here you go:\n```json\n\(AIFixture.programJSON)\n```"
        #expect(try Handoff.program(fromPasted: pasted, id: Self.id).exercises.count == 2)
        let program = try Handoff.program(fromPasted: AIFixture.programJSON, id: Self.id)
        #expect(try Handoff.reviewPrompt(program).contains(Schemas.review))
        #expect(try Handoff.review(fromPasted: AIFixture.reviewJSON).claimGrades.count == 2)
    }

    @Test func reviewPromptListsURLWhenNoDOI() throws {
        var program = try Handoff.program(fromPasted: AIFixture.programJSON, id: Self.id)
        program.sources[0].doi = nil
        program.sources[0].url = URL(string: "https://lattice.com/x")
        #expect(try Prompts.review(program).contains("doi: none, url: https://lattice.com/x"))
    }

    @Test func handoffRejectsNonJSON() {
        #expect(Handoff.extractJSON("no json") == "no json")
        #expect(throws: (any Error).self) { try Handoff.program(fromPasted: "nope", id: Self.id) }
    }

    @Test func schemasAreValidJSONWithClosedObjects() throws {
        for schema in [Schemas.program, Schemas.review] {
            let value = try JSONValue.parse(schema)
            #expect(value["additionalProperties"] == .bool(false))
        }
    }

    @Test(arguments: [nil, "not a url", "ftp://x", "https://ok.com"])
    func onlyWebURLsSurvive(_ string: String?) {
        #expect((ProgramDraft.webURL(string) != nil) == (string == "https://ok.com"))
    }

    @Test func draftLoadKindsMap() throws {
        func item(_ kind: String, kg: String = "null", mm: String = "null") throws -> Load {
            let json =
                #"{"exercise_id":"x","sets":1,"dose_kind":"reps","dose":1,"load_kind":"\#(kind)","load_kg":\#(kg),"edge_mm":\#(mm),"rest_seconds":0,"target_rpe":5}"#
            return try JSONResource.decode(ProgramDraft.ItemDraft.self, from: Data(json.utf8)).prescription.load
        }
        #expect(try item("bodyweight") == .bodyweight)
        #expect(try item("addedKg", kg: "5") == .addedKg(5))
        #expect(try item("addedKg") == .addedKg(0))
        #expect(try item("weight") == .weight(0))
        #expect(try item("weightedEdge", kg: "4", mm: "15") == .edge(mm: 15, kg: 4))
        #expect(try item("band") == .band)
    }
}
