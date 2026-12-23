import Foundation

/// Pain, rehab and flare-up questions asked from logged sessions; `RehabRule` decides the advice.
extension Setup {
    /// How long after a session its region is asked about: the pain model's "settled by next morning".
    static let settleHours = 12.0

    /// Regions with pain past the OK line (> 3/10) logged since last checked, where no unhealed condition is: each asks to
    /// go through triage. Quiet chronic conditions ask about a flare-up instead.
    public func newPains(in logs: [SessionLog], exercises: [Exercise.ID: Exercise]) -> [Region] {
        let covered = Set(conditions.filter { $0.phase < .healed }.map(\.region))
        let regions = logs.flatMap { log in
            log.sets.filter { $0.pain.map { !$0.isAcceptable } ?? false }.flatMap { set in
                (exercises[set.exerciseID]?.regions ?? []).filter { log.date > painChecked[$0] ?? .distantPast }
            }
        }
        return Set(regions).subtracting(covered).sorted()
    }

    /// In rehab: tendon and pulley conditions that progress through phases.
    var rehabbing: [Condition] { conditions.filter { $0.isActive && !$0.chronic } }

    /// The exercises that train an area in rehab: the workout asks about pain on their sets.
    public func rehabExercises(in exercises: [Exercise.ID: Exercise]) -> Set<Exercise.ID> {
        let regions = Set(rehabbing.map(\.region))
        return Set(exercises.values.filter { !regions.isDisjoint(with: $0.regions) }.map(\.id))
    }

    /// Sessions since `condition`'s phase began that trained its region: date and highest pain there, nil when none
    /// was given.
    func sessions(for condition: Condition, in logs: [SessionLog], exercises: [Exercise.ID: Exercise]) -> [(
        date: Date, pain: Int?
    )] {
        logs.filter { $0.date > condition.phaseStart }.sorted { $0.date < $1.date }.compactMap { log in
            let sets = log.sets.filter { exercises[$0.exerciseID]?.regions.contains(condition.region) == true }
            return sets.isEmpty ? nil : (log.date, sets.compactMap(\.pain?.value).max())
        }
    }

    /// Conditions to ask "since last session?" about: a session trained the region at least 12 h ago (the pain model's
    /// "settled by next morning") and hasn't been answered for.
    public func followUpsDue(in logs: [SessionLog], exercises: [Exercise.ID: Exercise], now: Date) -> [Condition] {
        rehabbing.filter { condition in
            let answered = condition.followUps?.last?.date ?? condition.phaseStart
            return sessions(for: condition, in: logs, exercises: exercises).contains {
                $0.date > answered && now.timeIntervalSince($0.date) >= Self.settleHours * 3_600
            }
        }
    }

    /// When the next follow-up question falls due, if a rehab session awaits one.
    public func followUpDue(in logs: [SessionLog], exercises: [Exercise.ID: Exercise]) -> Date? {
        rehabbing.compactMap { condition in
            let answered = condition.followUps?.last?.date ?? condition.phaseStart
            return sessions(for: condition, in: logs, exercises: exercises).first { $0.date > answered }
                .map { $0.date.addingTimeInterval(Self.settleHours * 3_600) }
        }.min()
    }

    /// Phase suggestions, each once per new session after the last answer.
    public func rehabAdvice(in logs: [SessionLog], exercises: [Exercise.ID: Exercise], now: Date) -> [(
        condition: Condition, advice: RehabAdvice
    )] {
        rehabbing.compactMap { condition in
            let sessions = sessions(for: condition, in: logs, exercises: exercises)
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
        // Healed: the injury limits nothing any more; its Program's last phase stays on as care.
        guard conditions[k].phase == .healed, let g = goals.firstIndex(where: { $0.id == conditions[k].goalID })
        else { return }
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

    /// Quiet chronic conditions with pain logged on their region since last asked: is it flaring up?
    public func flareUps(in logs: [SessionLog], exercises: [Exercise.ID: Exercise]) -> [Condition] {
        conditions.filter { condition in
            condition.isDormant
                && logs.contains { log in
                    log.date > condition.since
                        && log.sets.contains {
                            $0.pain.map { $0.value > 0 } == true
                                && exercises[$0.exerciseID]?.regions.contains(condition.region) == true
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
