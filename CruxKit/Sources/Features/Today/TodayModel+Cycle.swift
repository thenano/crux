import Domain
import Foundation

/// Opt-in period tracking: the period tap, clinician flags and her weak-stretch choice.
extension TodayModel {
    /// Opt-in period tracking is on.
    public var tracksCycle: Bool { setup.profile.cycle != nil }

    /// The period logged in the last few days, or moved further back today, if any: shown instead of "Period started".
    public var period: Cycle.Period? {
        guard let cycle = setup.profile.cycle else { return nil }
        let touched = periodTouched.map { calendar.isDate($0, inSameDayAs: now()) } ?? false
        return cycle.recent(now: now(), calendar: calendar) ?? (touched ? cycle.periods.last : nil)
    }

    /// The last start and the next expected one, once a period is logged.
    public var periodDates: (last: Date, next: Date?)? {
        setup.profile.cycle.flatMap { cycle in
            cycle.periods.last.map { ($0.start, cycle.expected(calendar: calendar)) }
        }
    }

    /// The days the logged period may be moved to.
    public var periodRange: ClosedRange<Date> {
        setup.profile.cycle?.movable(now: now(), calendar: calendar) ?? now()...now()
    }

    public var cycleFlags: [CycleFlag] { setup.profile.cycle?.flags(now: now(), calendar: calendar) ?? [] }

    /// Offer a choice for her weak stretch: once per period, until she picks one.
    public var cycleSuggested: Bool {
        setup.profile.cycle?.suggests(weak: weakStretch) ?? false
    }

    /// Her answer to the weak-stretch card; nil is "not now". Either way, not asked again this cycle.
    public func choose(_ choice: Cycle.Choice?) async {
        let event: UsageEvent =
            switch choice {
            case .deload: .cycleDeloadChosen
            case .ease: .cycleEaseApplied
            case nil: .cycleEaseDismissed
            }
        await commit(event) { [now, weakStretch] in
            $0.profile.cycle?.choice = choice
            $0.profile.cycle?.weak = weakStretch
            $0.profile.cycle?.asked = now()
        }
    }

    public func stopCycleChoice() async {
        await commit(.cycleEaseStopped) { [now] in
            $0.profile.cycle?.choice = nil
            $0.profile.cycle?.asked = now()
        }
    }

    func eased(_ date: Date) -> Bool { setup.profile.cycle?.eases(date, calendar: calendar) ?? false }

    public func periodStarted() async {
        guard tracksCycle, period == nil else { return }
        periodTouched = now()
        await commit(.periodLogged) { [now] in $0.profile.cycle?.periods.append(Cycle.Period(start: now())) }
    }

    /// It started on another day than the tap.
    public func movePeriod(to start: Date) async {
        guard let cycle = setup.profile.cycle, period != nil else { return }
        periodTouched = now()
        await commit(.periodMoved) { $0.profile.cycle?.periods[cycle.periods.count - 1].start = start }
    }

    /// Due but not here: asked again tomorrow.
    public func periodNotYet() async {
        await commit(.periodNotYet, reschedule: false) { [now] in $0.profile.cycle?.waited = now() }
    }

    public func period(heavy: Bool) async {
        guard let cycle = setup.profile.cycle, period != nil else { return }
        await commit(.periodHeavy, reschedule: false) {
            $0.profile.cycle?.periods[cycle.periods.count - 1].heavy = heavy
        }
    }

    public func undoPeriod() async {
        guard period != nil else { return }
        periodTouched = nil
        await commit(.periodUndone) { _ = $0.profile.cycle?.periods.removeLast() }
    }

    /// The user read the clinician flags; they show again only for a new reason.
    public func answerCycleFlags() async {
        await commit(.cycleFlagAnswered, reschedule: false) { [now] in $0.profile.cycle?.answered = now() }
    }
}
