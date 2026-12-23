/// A counted control, screen or feature. No health data, no ids: the raw value is all that is stored.
public enum UsageEvent: String, CaseIterable, Codable, Sendable {
    case workoutStarted, workoutFinished
    case workoutPause, workoutResume, workoutDone, workoutSkip, workoutBack, setRated, painReported
    case sessionFeel, sessionAmount, sessionSaved
    case onboardingNext, onboardingBack, onboardingGoal, onboardingCondition, onboardingEquipment, onboardingFinished
    case locationChanged, trainedOnRestDay, planDayOpened, planBlockOpened, planWeekStepped, videoOpened, cuesOpened,
        exerciseSwapped,
        exerciseRemoved, exerciseRestored, equipmentLacking, sessionTrimmed, sessionKeptLong
    case dataExported
    case researchDirect, researchHandoff, researchApproved, researchDiscarded, researchLater, researchBackground
    case planEdited
    case feedbackAsked, feedbackApplied, feedbackDiscarded, feedbackOnDevice, feedbackChangeToggled
    case onboardingSideGoal, onboardingTriage, flareUp, notFlaring, healthShared, aiKeySaved, aiKeyRemoved, aiKeyOpened,
        painChecked,
        painDismissed, volumeApplied, volumeDismissed, readinessWeak,
        readinessNormal, readinessStrong, rehabFollowUp, rehabAdvanced, rehabSteppedBack, rehabDismissed,
        periodLogged, periodHeavy, periodUndone, periodMoved, periodNotYet, cycleFlagAnswered, onboardingCycle,
        cycleEaseApplied, cycleEaseDismissed, cycleEaseStopped, cycleDeloadChosen,
        onboardingAnswer, planEditOpened, deleteAsked, deleteCancelled, workoutClosed,
        notificationsAsked, notificationsAllowed, alertToggled, calendarOpened, calendarAdded, calendarDenied,
        calendarRemoved, clashMoved, clashKept, equipmentAdded, workoutEnded, painToggled, ratingPicked, healthIncluded,
        triageCancelled, editCancelled, replyReady, loadCorrected, planSkippedToggled, sideMovedToPains, healAsked,
        healConfirmed, healCancelled
}

/// On-device counters. They leave only through the user's own share.
public protocol UsageCounter: Sendable {
    func record(_ event: UsageEvent) async
    func counts() async -> [UsageEvent: Int]
    func deleteAll() async
}
