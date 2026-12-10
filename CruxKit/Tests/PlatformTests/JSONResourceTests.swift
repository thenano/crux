import Foundation
import Testing

@testable import Platform

struct JSONResourceTests {
    struct Sample: Decodable, Equatable {
        let videoUrl: String
    }

    @Test func decodesSnakeCaseKeys() throws {
        let data = Data(#"{"video_url":"https://example.com"}"#.utf8)
        #expect(try JSONResource.decode(Sample.self, from: data) == Sample(videoUrl: "https://example.com"))
    }

    @Test func throwsOnInvalidJSON() {
        #expect(throws: DecodingError.self) {
            try JSONResource.decode(Sample.self, from: Data("{}".utf8))
        }
    }
}
