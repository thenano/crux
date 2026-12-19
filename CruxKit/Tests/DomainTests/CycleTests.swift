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

struct CyclePatternTests {
    let calendar = Calendar(identifier: .gregorian)
    let day0 = Date(timeIntervalSince1970: 1_800_000_000)
    func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: day0)! }
    func log(_ n: Int, _ r: Readiness?) -> SessionLog {
        SessionLog(id: UUID(), sessionID: UUID(), date: day(n), readiness: r)
    }
    var cycle: Cycle { Cycle(hormonal: false, periods: [0, 28, 57, 84].map { .init(start: day($0)) }) }
    /// Weak 3 days before each next start, normal mid-cycle.
    func logs(weakIn cycles: [Int]) -> [SessionLog] {
        [(0, 28), (28, 57), (57, 84)].enumerated().flatMap { k, c in
            [log(c.0 + 10, .normal), log(c.0 + 14, nil), log(c.1 - 3, cycles.contains(k) ? .weak : .normal)]
        }
    }

    @Test func weakBeforeThePeriodInTwoOfThreeCyclesIsAPattern() {
        #expect(cycle.pattern(logs(weakIn: [0, 2]), calendar: calendar))
        #expect(!cycle.pattern(logs(weakIn: [1]), calendar: calendar))
    }

    @Test func weakAllCycleLongIsNoPattern() {
        let everywhere = logs(weakIn: [0, 1, 2]).map {
            SessionLog(id: $0.id, sessionID: $0.sessionID, date: $0.date, readiness: .weak)
        }
        #expect(!cycle.pattern(everywhere, calendar: calendar))
    }

    @Test func needsThreeRegularNaturalCycles() {
        let weak = logs(weakIn: [0, 1, 2])
        var c = cycle
        c.periods.removeFirst()
        #expect(!c.pattern(weak, calendar: calendar))
        c = cycle
        c.periods[3].start = day(95)
        #expect(!c.pattern(weak, calendar: calendar))
        c = cycle
        c.hormonal = true
        #expect(!c.pattern(weak, calendar: calendar))
    }

    @Test func windowIsTheWeekBeforeTheNextPredictedStart() {
        // Mean 28 days → next start day 112; window days 105–111.
        #expect(!cycle.window(contains: day(104), calendar: calendar))
        #expect(cycle.window(contains: day(105), calendar: calendar))
        #expect(cycle.window(contains: day(111), calendar: calendar))
        #expect(!cycle.window(contains: day(112), calendar: calendar))
        #expect(!Cycle(hormonal: false).window(contains: day(0), calendar: calendar))
    }

    @Test func oldLogsDecodeWithoutEasing() throws {
        let json = #"{"hormonal":false,"periods":[],"answered":0}"#
        let c = try JSONDecoder().decode(Cycle.self, from: Data(json.utf8))
        #expect(!c.ease && c.asked == .distantPast)
        let round = try JSONDecoder().decode(Cycle.self, from: JSONEncoder().encode(cycle))
        #expect(round == cycle)
    }
}
