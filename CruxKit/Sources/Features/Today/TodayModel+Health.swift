import Domain
import Foundation

/// Pain, flare-up, rehab and volume questions from logged sessions.
extension TodayModel {
    /// Chronic conditions flaring up, until the user says they've settled.
    public var flaring: [Condition] { setup.conditions.filter { $0.chronic && $0.flaring } }

    /// Whether a chronic condition is flaring up (from a flare-up question) or still is (from a settled question).
    /// Flaring runs its care as rehab; settled lets it rest again.
    public func answer(_ condition: Condition.ID, flaring: Bool) async {
        flareUps.removeAll { $0.id == condition }
        await commit(flaring ? .flareUp : .notFlaring) { [now] in $0.answer(condition, flaring: flaring, now: now()) }
    }

    /// The user answered a pain row: checking it (triage follows) or not now. Either way it stops asking until new pain.
    public func check(pain region: Region, dismissed: Bool) async {
        newPains.removeAll { $0 == region }
        await commit(dismissed ? .painDismissed : .painChecked, reschedule: false) { [now] in
            $0.painChecked[region] = now()
        }
    }

    public func followUp(_ condition: Condition.ID, _ trend: Trend) async {
        await commit(.rehabFollowUp, reschedule: false) { [now] in $0.followUp(condition, trend, now: now()) }
    }

    /// "Healed" on the follow-up asks first: it ends every limit at once.
    public func askHealed(_ condition: Condition.ID) async {
        healing = condition
        await usage.record(.healAsked)
    }

    /// Yes ends rehab and keeps its last phase as care; no brings the follow-up back.
    public func healed(_ condition: Condition.ID, sure: Bool) async {
        healing = nil
        guard sure else { return await usage.record(.healCancelled) }
        await commit(.healConfirmed) { [now] in $0.heal(condition, now: now()) }
    }

    /// A phase suggestion: applied moves the phase and rebuilds the plan; not now waits for the next session.
    public func answer(_ suggestion: RehabSuggestion, apply: Bool) async {
        rehab.removeAll { $0.id == suggestion.id }
        let event: UsageEvent =
            !apply || suggestion.advice == .clinician
            ? .rehabDismissed : suggestion.advice == .advance ? .rehabAdvanced : .rehabSteppedBack
        await commit(event) { [now] in $0.answer(suggestion.condition.id, suggestion.advice, apply: apply, now: now()) }
    }

    /// The volume suggestion, applied or not now; either way only later answers count.
    public func answerVolume(apply: Bool) async {
        let edit = apply ? volume : nil
        volume = nil
        await commit(apply ? .volumeApplied : .volumeDismissed) { [now] in
            if let edit { $0.apply(edit) }
            $0.volumeAsked = now()
        }
    }
}
