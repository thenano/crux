import Foundation

/// Pain, rehab and flare-up questions asked from logged sessions; `RehabRule` decides the advice.
extension Setup {
    /// How long after a session its region is asked about: the pain model's "settled by next morning".
    static let settleHours = 12.0

    /// Each Program's exercises.
    public typealias Members = [Program.ID: Set<Exercise.ID>]

    /// `id` trains `condition`: it loads its area, or its own Program runs it, whatever research labelled it.
    func trains(_ id: Exercise.ID, _ condition: Condition, _ exercises: [Exercise.ID: Exercise], _ members: Members)
        -> Bool
    {
        let program = goals.first { $0.id == condition.goalID }?.programID
        return condition.region.map { exercises[id]?.regions.contains($0) == true } == true
            || program.flatMap { members[$0]?.contains(id) } == true
    }

    /// Regions with pain past the OK line (> 3/10) logged since last checked, where no unhealed condition is: each asks to
    /// go through triage. Quiet chronic conditions ask about a flare-up instead.
    public func newPains(in logs: [SessionLog], exercises: [Exercise.ID: Exercise], members: Members = [:]) -> [Region]
    {
        let unhealed = conditions.filter { $0.phase < .healed }
        let covered = Set(unhealed.compactMap(\.region))
        // An injury with no area of its own answers for its Program's exercises.
        let typed = unhealed.filter { $0.region == nil }
        let regions = logs.flatMap { log in
            log.sets.filter { set in
                set.pain.map { !$0.isAcceptable } ?? false
                    && !typed.contains { trains(set.exerciseID, $0, exercises, members) }
            }.flatMap { set in
                (exercises[set.exerciseID]?.regions ?? []).filter { log.date > painChecked[$0] ?? .distantPast }
            }
        }
        return Set(regions).subtracting(covered).sorted()
    }

    /// In rehab: tendon and pulley conditions that progress through phases.
    var rehabbing: [Condition] { conditions.filter { $0.isActive && !$0.chronic } }

    /// The exercises that train an injury in rehab: the workout asks about pain on their sets.
    public func rehabExercises(in exercises: [Exercise.ID: Exercise], members: Members = [:]) -> Set<Exercise.ID> {
        Set(exercises.keys.filter { id in rehabbing.contains { trains(id, $0, exercises, members) } })
    }

    /// Sessions since `condition`'s phase began that trained it: date and highest pain there, nil when none
    /// was given.
    func sessions(
        for condition: Condition, in logs: [SessionLog], exercises: [Exercise.ID: Exercise], members: Members = [:]
    ) -> [(
        date: Date, pain: Int?
    )] {
        logs.filter { $0.date > condition.phaseStart }.sorted { $0.date < $1.date }.compactMap { log in
            let sets = log.sets.filter { trains($0.exerciseID, condition, exercises, members) }
            return sets.isEmpty ? nil : (log.date, sets.compactMap(\.pain?.value).max())
        }
    }

    /// Conditions to ask "since last session?" about: a session trained it at least 12 h ago (the pain model's
    /// "settled by next morning") and hasn't been answered for.
    public func followUpsDue(
        in logs: [SessionLog], exercises: [Exercise.ID: Exercise], members: Members = [:], now: Date
    ) -> [Condition] {
        rehabbing.filter { condition in
            let answered = condition.followUps?.last?.date ?? condition.phaseStart
            return sessions(for: condition, in: logs, exercises: exercises, members: members).contains {
                $0.date > answered && now.timeIntervalSince($0.date) >= Self.settleHours * 3_600
            }
        }
    }

    /// When the next follow-up question falls due, if a rehab session awaits one.
    public func followUpDue(in logs: [SessionLog], exercises: [Exercise.ID: Exercise], members: Members = [:]) -> Date?
    {
        rehabbing.compactMap { condition in
            let answered = condition.followUps?.last?.date ?? condition.phaseStart
            return sessions(for: condition, in: logs, exercises: exercises, members: members).first {
                $0.date > answered
            }
            .map { $0.date.addingTimeInterval(Self.settleHours * 3_600) }
        }.min()
    }

    /// Phase suggestions, each once per new session after the last answer.
    public func rehabAdvice(
        in logs: [SessionLog], exercises: [Exercise.ID: Exercise], members: Members = [:], now: Date
    ) -> [(
        condition: Condition, advice: RehabAdvice
    )] {
        rehabbing.compactMap { condition in
            let sessions = sessions(for: condition, in: logs, exercises: exercises, members: members)
            guard let last = sessions.last, last.date > condition.advised ?? .distantPast else { return nil }
            let followUps = condition.followUps ?? []
            let worse = followUps.filter { $0.trend == .worse && now.timeIntervalSince($0.date) <= 14 * 86_400 }
            let days = Int(now.timeIntervalSince(condition.phaseStart) / 86_400)
            return RehabRule().advise(
                condition, sessions: sessions.map(\.pain), followUps: followUps.map(\.trend), days: days,
                recentWorse: worse.count
            ).map { (condition, $0) }
        }
    }

    public mutating func followUp(_ id: Condition.ID, _ trend: Trend, now: Date) {
        guard let k = conditions.firstIndex(where: { $0.id == id }) else { return }
        conditions[k].followUps = (conditions[k].followUps ?? []) + [FollowUp(date: now, trend: trend)]
    }

    /// A phase suggestion answered: applied moves the phase (a new one starts its own count), either way it waits for
    /// the next session.
    public mutating func answer(_ id: Condition.ID, _ advice: RehabAdvice, apply: Bool, now: Date) {
        guard let k = conditions.firstIndex(where: { $0.id == id }) else { return }
        conditions[k].advised = now
        guard apply, advice != .clinician else { return }
        let phase = conditions[k].phase
        conditions[k].phase = advice == .advance ? phase.next : phase.previous
        conditions[k].phaseSince = now
        conditions[k].followUps = []
        if conditions[k].phase == .healed { heal(id, now: now) }
    }

    /// Healed, by phase or because the user says so: the injury limits nothing any more; its Program's last phase stays
    /// on as care.
    public mutating func heal(_ id: Condition.ID, now: Date) {
        guard let k = conditions.firstIndex(where: { $0.id == id }) else { return }
        conditions[k].phase = .healed
        conditions[k].phaseSince = now
        conditions[k].followUps = []
        guard let g = goals.firstIndex(where: { $0.id == conditions[k].goalID }) else { return }
        goals[g].role = .maintenance
    }

    /// Where `goal`'s injury stands in the plan: an injury in rehab or healed, or a chronic one flaring up. Quiet
    /// chronic care and goals without a condition follow the calendar.
    func stage(of goal: Goal, now: Date, calendar: Calendar) -> RehabStage? {
        guard let condition = conditions.first(where: { $0.goalID == goal.id }), !condition.isDormant else {
            return nil
        }
        let first = Plan.firstDay(start, calendar: calendar)
        let week = { (date: Date) in max(0, calendar.days(from: first, to: max(first, date))) / 7 }
        return RehabStage(phase: condition.phase, since: week(condition.phaseStart), now: week(now))
    }

    /// Quiet chronic conditions with pain logged on what trains them since last asked: is it flaring up?
    public func flareUps(in logs: [SessionLog], exercises: [Exercise.ID: Exercise], members: Members = [:])
        -> [Condition]
    {
        conditions.filter { condition in
            condition.isDormant
                && logs.contains { log in
                    log.date > condition.since
                        && log.sets.contains {
                            $0.pain.map { $0.value > 0 } == true
                                && trains($0.exerciseID, condition, exercises, members)
                        }
                }
        }
    }

    /// The user's answer about a chronic condition: flaring (or not), or settled again.
    public mutating func answer(_ id: Condition.ID, flaring: Bool, now: Date) {
        guard let k = conditions.firstIndex(where: { $0.id == id }) else { return }
        conditions[k].flaring = flaring
        conditions[k].since = now
    }
}
