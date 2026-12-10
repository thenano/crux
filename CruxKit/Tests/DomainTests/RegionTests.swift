import Foundation
import Testing

@testable import Domain

struct RegionTests {
    @Test(arguments: Region.allCases)
    func roundTripsThroughJSON(_ region: Region) throws {
        let data = try JSONEncoder().encode(region)
        #expect(try JSONDecoder().decode(Region.self, from: data) == region)
    }

    @Test func decodesFromRawValue() throws {
        let data = Data(#""fingers""#.utf8)
        #expect(try JSONDecoder().decode(Region.self, from: data) == .fingers)
    }
}
