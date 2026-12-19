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
    static let starts = [0, 28, 57, 84, 112]
    var cycle: Cycle { Cycle(hormonal: false, periods: Self.starts.map { .init(start: day($0)) }) }
    var whole: [(Int, Int)] { Array(zip(Self.starts, Self.starts.dropFirst())) }
    /// Per cycle: `answer` on day `after` of the cycle in the listed cycles, normal mid-cycle, one unanswered.
    func logs(_ answer: Readiness, after: (Int, Int) -> Int, in cycles: [Int]) -> [SessionLog] {
        whole.enumerated().flatMap { k, c in
            [log(c.0 + 15, .normal), log(c.0 + 16, nil), log(after(c.0, c.1), cycles.contains(k) ? answer : .normal)]
        }
    }

    @Test func weakBeforeThePeriodInThreeOfFourCyclesIsAPattern() {
        let late = { (_: Int, next: Int) in next - 3 }
        #expect(cycle.pattern(.weak, in: logs(.weak, after: late, in: [0, 1, 3]), calendar: calendar) == .before(0))
        #expect(cycle.pattern(.weak, in: logs(.weak, after: late, in: [0, 2]), calendar: calendar) == nil)
    }

    @Test func anyStretchCountsAndStrongToo() {
        let early = { (start: Int, _: Int) in start + 4 }
        #expect(
            cycle.pattern(.strong, in: logs(.strong, after: early, in: [0, 1, 2, 3]), calendar: calendar) == .after(0))
        #expect(cycle.pattern(.weak, in: logs(.strong, after: early, in: [0, 1, 2, 3]), calendar: calendar) == nil)
    }

    @Test func weakAllCycleLongIsNoPattern() {
        let everywhere = logs(.weak, after: { $1 - 3 }, in: [0, 1, 2, 3]).map {
            SessionLog(id: $0.id, sessionID: $0.sessionID, date: $0.date, readiness: .weak)
        }
        #expect(cycle.pattern(.weak, in: everywhere, calendar: calendar) == nil)
    }

    @Test func needsFourRegularNaturalCycles() {
        let weak = logs(.weak, after: { $1 - 3 }, in: [0, 1, 2, 3])
        var c = cycle
        c.periods.removeFirst()
        #expect(c.pattern(.weak, in: weak, calendar: calendar) == nil)
        c = cycle
        c.periods[4].start = day(123)
        #expect(c.pattern(.weak, in: weak, calendar: calendar) == nil)
        c = cycle
        c.hormonal = true
        #expect(c.pattern(.weak, in: weak, calendar: calendar) == nil)
        #expect(c.predicted(until: day(200), calendar: calendar).isEmpty)
    }

    @Test func stretchesArePredictedFromTheMeanLength() {
        // Mean 28 → next starts 140, 168.
        #expect(
            cycle.predicted(until: day(170), calendar: calendar)
                == [112, 140, 168].map { calendar.startOfDay(for: day($0)) })
        var c = cycle
        #expect(
            !c.eases(day(135), calendar: calendar)
                && c.deloadWeeks(planStart: day0, weeks: 30, calendar: calendar).isEmpty)
        c.weak = .before(0)
        c.choice = .ease
        #expect(c.eases(day(133)) && c.eases(day(139)) && !c.eases(day(140)) && !c.eases(day(132)))
        c.choice = .deload
        // Middles: 136 → week 19, 164 → week 23, 192 → week 27, 220 → week 31 (past 30 weeks).
        #expect(c.deloadWeeks(planStart: day0, weeks: 30, calendar: calendar) == [19, 23, 27])
        #expect(c.deloadWeeks(planStart: day(150), weeks: 2, calendar: calendar) == [2])
        #expect(
            Stretch.after(0).text == "days 1–7 of your cycle" && Stretch.before(0).text == "the week before your period"
        )
        #expect(Stretch.before(2).text == "9–3 days before your period")
    }

    @Test func oldLogsDecodeWithoutAChoice() throws {
        let json = #"{"hormonal":false,"periods":[],"answered":0}"#
        let c = try JSONDecoder().decode(Cycle.self, from: Data(json.utf8))
        #expect(c.choice == nil && c.weak == nil && c.asked == .distantPast)
        var chosen = cycle
        chosen.choice = .deload
        chosen.weak = .after(3)
        let round = try JSONDecoder().decode(Cycle.self, from: JSONEncoder().encode(chosen))
        #expect(round == chosen)
    }
}

extension Cycle {
    fileprivate func eases(_ date: Date) -> Bool { eases(date, calendar: Calendar(identifier: .gregorian)) }
}
