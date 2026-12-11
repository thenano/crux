import Domain
import Foundation
import Testing

@testable import Platform

struct CrossrefVerifierTests {
    static func source(
        doi: String? = "10.1186/abc", url: URL? = nil,
        title: String = "Eccentric training for lateral elbow tendinopathy",
        authors: [String] = ["Tyler TF"], year: Int = 2010
    ) -> Source {
        Source(id: "s", title: title, authors: authors, year: year, kind: .rct, doi: doi, url: url, peerReviewed: true)
    }

    static func work(
        title: String = "Eccentric training for lateral elbow tendinopathy: an RCT", family: String = "Tyler",
        year: Int = 2010, updates: String = "[]"
    ) -> String {
        #"{"message":{"title":["\#(title)"],"author":[{"family":"\#(family)"},{"given":"X"}],"issued":{"date-parts":[[\#(year),3]]},"updated-by":\#(updates)}}"#
    }

    func verify(_ source: Source, _ responses: [(Int, String)] = [], error: (any Error)? = nil) async -> (
        Verification, FakeHTTP
    ) {
        let http = FakeHTTP(responses, error: error)
        return (await CrossrefVerifier(http: http, retryDelay: .zero).verify(source), http)
    }

    @Test func matchingWorkResolvesAndSendsOnlyTheDOI() async {
        let (v, http) = await verify(Self.source(), [(200, Self.work())])
        #expect(v == .resolved)
        #expect(http.requests.map(\.url?.absoluteString) == ["https://api.crossref.org/works/10.1186/abc"])
        #expect(http.requests[0].value(forHTTPHeaderField: "User-Agent") == "Crux/1.0")
    }

    @Test func retractionIsDetected() async {
        #expect(
            await verify(Self.source(), [(200, Self.work(updates: #"[{"type":"correction"},{"type":"retraction"}]"#))])
                .0 == .retracted)
        #expect(await verify(Self.source(), [(200, Self.work(title: "RETRACTED: Eccentric training"))]).0 == .retracted)
    }

    @Test(arguments: [
        work(title: "Knee replacement outcomes"), work(family: "Smith"), work(year: 2015),
    ])
    func metadataMismatch(_ body: String) async {
        #expect(await verify(Self.source(), [(200, body)]).0 == .mismatch)
    }

    @Test func noAuthorsCitedSkipsAuthorCheck() async {
        #expect(await verify(Self.source(authors: []), [(200, Self.work(family: "Smith"))]).0 == .resolved)
    }

    @Test func missingFieldsMismatch() async {
        #expect(await verify(Self.source(), [(200, #"{"message":{}}"#)]).0 == .mismatch)
    }

    @Test func retriesRateLimitTwice() async {
        let (ok, http) = await verify(Self.source(), [(429, ""), (429, ""), (200, Self.work())])
        #expect(ok == .resolved && http.requests.count == 3)
        let (limited, again) = await verify(Self.source(), [(429, ""), (429, ""), (429, ""), (200, Self.work())])
        #expect(limited == .unchecked && again.requests.count == 3)
    }

    @Test func defaultRetryDelayIsTwoSeconds() {
        #expect(CrossrefVerifier(http: FakeHTTP()).retryDelay == .seconds(2))
    }

    @Test func unknownDOIMismatches() async {
        #expect(await verify(Self.source(), [(404, "")]).0 == .mismatch)
    }

    @Test func serverTroubleLeavesUnchecked() async {
        #expect(await verify(Self.source(), [(503, "")]).0 == .unchecked)
        #expect(await verify(Self.source(), [(200, "not json")]).0 == .unchecked)
        #expect(await verify(Self.source(), error: URLError(.notConnectedToInternet)).0 == .unchecked)
    }

    @Test func doiIsPathEncoded() async {
        let (_, http) = await verify(Self.source(doi: "10.1016/S0140-6736(97)11096-0"), [(404, "")])
        #expect(
            http.requests[0].url?.absoluteString == "https://api.crossref.org/works/10.1016/S0140-6736(97)11096-0")
    }

    @Test func linkOnlySourcesAreNeverFetched() async {
        let (v, http) = await verify(Self.source(doi: nil, url: URL(string: "https://evil.example/?pain=6")!))
        #expect(v == .unchecked && http.requests.isEmpty)
    }

    @Test(arguments: ["10.1/x", "not-a-doi", "10.1186/../../members", "10.1186/x?q=1", "10.1186/a b"])
    func malformedDOIsAreRejectedWithoutRequest(_ doi: String) async {
        let (v, http) = await verify(Self.source(doi: doi))
        #expect(v == .mismatch && http.requests.isEmpty)
    }

    @Test func authorsMatchWholeWordsOnly() async {
        #expect(await verify(Self.source(authors: ["Lin X"]), [(200, Self.work(family: "Li"))]).0 == .mismatch)
        #expect(await verify(Self.source(authors: ["Li X"]), [(200, Self.work(family: "Li"))]).0 == .resolved)
    }

    @Test func similarityIsJaccard() {
        #expect(CrossrefVerifier.similarity("A b", "a B c") == 2.0 / 3.0)
        #expect(CrossrefVerifier.similarity("", "") == 0)
    }
}
