import Testing

@testable import Domain

struct ScalesTests {
    @Test(arguments: [(0.0, 1.0), (7.3, 7.5), (8.2, 8.0), (12, 10)])
    func rpeRoundsAndClamps(input: Double, expected: Double) {
        #expect(RPE(input).value == expected)
    }

    @Test func rpeOrders() {
        #expect(RPE(7) < RPE(9.5))
    }

    @Test(arguments: [(-2, 0, true), (3, 3, true), (4, 4, false), (11, 10, false)])
    func painClampsAndRule(input: Int, expected: Int, acceptable: Bool) {
        #expect(Pain(input).value == expected)
        #expect(Pain(input).isAcceptable == acceptable)
    }

    @Test func painOrders() {
        #expect(Pain(2) < Pain(5))
    }

    @Test func gradesRankWithinScale() throws {
        let a = try #require(Grade("7B+", .boulder))
        let b = try #require(Grade("7b+", .sport))
        #expect(a.rank == 12 && b.rank == 12)
        #expect(Grade("7b+", .boulder) == nil)
        #expect(try Fixture.roundTrip(a) == a)
    }

    @Test func weekdaysOrder() {
        #expect(Weekday.monday < .sunday)
    }
}
