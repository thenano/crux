import Foundation
import Testing

@testable import Domain

struct CycleTests {
    let calendar = Calendar(identifier: .gregorian)
    let day0 = Date(timeIntervalSince1970: 1_800_000_000)
    func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: day0)! }

    @Test func noPeriodsNoFlags() {
        #expect(Cycle(hormonal: false).flags(now: day0, calendar: calendar).isEmpty)
        #expect(Cycle(hormonal: false).recent(now: day0, calendar: calendar) == nil)
    }

    @Test func threeMonthsWithoutAPeriodIsFlaggedOnce() {
        var c = Cycle(hormonal: false, periods: [.init(start: day0)])
        #expect(c.flags(now: day(89), calendar: calendar).isEmpty)
        #expect(c.flags(now: day(90), calendar: calendar) == [.missed])
        c.answered = day(91)
        #expect(c.flags(now: day(120), calendar: calendar).isEmpty)
        c.hormonal = true
        c.answered = .distantPast
        #expect(c.flags(now: day(120), calendar: calendar).isEmpty)
    }

    @Test func heavyPeriodIsFlaggedUntilAnswered() {
        var c = Cycle(hormonal: true, periods: [.init(start: day0, heavy: true)])
        #expect(c.flags(now: day(1), calendar: calendar) == [.heavy])
        c.answered = day(1)
        #expect(c.flags(now: day(2), calendar: calendar).isEmpty)
        c.periods.append(.init(start: day(28), heavy: true))
        #expect(c.flags(now: day(28), calendar: calendar) == [.heavy])
    }

    @Test func aTapWithinTenDaysIsTheSamePeriod() {
        let c = Cycle(hormonal: false, periods: [.init(start: day0)])
        #expect(c.recent(now: day(9), calendar: calendar)?.start == day0)
        #expect(c.recent(now: day(10), calendar: calendar) == nil)
    }
}
