import Foundation
import Platform

/// Records requests and answers from a script. No network.
final class FakeHTTP: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [(Int, Data)]
    private(set) var requests: [URLRequest] = []
    var error: (any Error)?

    init(_ responses: [(Int, String)] = [], error: (any Error)? = nil) {
        self.responses = responses.map { ($0.0, Data($0.1.utf8)) }
        self.error = error
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try lock.withLock {
            requests.append(request)
            if let error { throw error }
            let (status, body) = responses.isEmpty ? (200, Data()) : responses.removeFirst()
            return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }
}
