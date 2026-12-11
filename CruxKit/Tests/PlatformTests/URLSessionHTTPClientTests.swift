import Foundation
import Testing

@testable import Platform

/// In-memory URLProtocol; no network.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var response: URLResponse?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        client?.urlProtocol(self, didReceive: Self.response!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("ok".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized) struct URLSessionHTTPClientTests {
    let url = URL(string: "https://example.com/x")!

    func client() -> URLSessionHTTPClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return URLSessionHTTPClient(session: URLSession(configuration: config))
    }

    @Test func returnsBodyAndStatus() async throws {
        StubProtocol.response = HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)
        let (data, response) = try await client().data(for: URLRequest(url: url))
        #expect(String(decoding: data, as: UTF8.self) == "ok" && response.statusCode == 201)
    }

    @Test func nonHTTPResponseThrows() async {
        StubProtocol.response = URLResponse(url: url, mimeType: nil, expectedContentLength: 2, textEncodingName: nil)
        await #expect(throws: URLError.self) { try await client().data(for: URLRequest(url: url)) }
    }

    @Test func defaultsToSharedSession() {
        #expect(URLSessionHTTPClient().session === URLSession.shared)
    }
}
