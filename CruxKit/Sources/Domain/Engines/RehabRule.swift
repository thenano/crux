import Foundation

/// How the injured area feels at the next session, compared with the last.
public enum Trend: String, CaseIterable, Codable, Sendable {
    case better, same, worse
}

public struct FollowUp: Hashable, Codable, Sendable {
    public let date: Date
    public let trend: Trend

    public init(date: Date, trend: Trend) {
        self.date = date
        self.trend = trend
    }
}

/// What the rules suggest for an injury in rehab. Suggestions only: the user confirms.
public enum RehabAdvice: Hashable, Sendable {
    case clinician, stepBack, advance
}

/// Phase progression for tendon and pulley injuries, from session pain on the region and next-session follow-ups.
/// Bands: ≤ 3/10 green, 4–5 hold, ≥ 6 step back (Silbernagel 2007 pain-monitoring model, made stricter; Ageberg
/// 2010). Criteria, not time, move a tendon on (Malliaras 2015); floors and counts are our assumptions. Pulley floors
/// follow Schöffl's grade II, or III after a pop (very low evidence). Chronic conditions (OA, back) don't progress:
/// they flare and settle. See design/rehab-progression-research.md.
public struct RehabRule: Sendable {
    public init() {}

    /// Days a phase lasts at least before advancing.
    public static func floor(_ phase: RehabPhase, tissue: Tissue, popped: Bool) -> Int {
        switch (tissue, phase) {
        case (.tendon, .acute): 3
        case (.tendon, .protected): 7
        case (.tendon, _): 21
        case (.pulley, .acute): popped ? 14 : 10
        case (.pulley, .protected): popped ? 14 : 18
        case (.pulley, _): popped ? 28 : 14
        }
    }

    /// `sessions`: the highest pain on the region in each session since the phase began, oldest first; nil
    /// when none was given, which never counts as pain-free. Moving on looks at the last three rated sessions and answers
    /// (our assumption).
    public func advise(
        _ condition: Condition, sessions: [Int?], followUps: [Trend], days: Int, recentWorse: Int
    ) -> RehabAdvice? {
        guard condition.isActive, !condition.chronic, let latest = sessions.last else { return nil }
        let last = latest ?? 0
        let tissue = condition.tissue ?? .tendon
        let worseTwice = followUps.suffix(2) == [.worse, .worse]
        let floor = Self.floor(condition.phase, tissue: tissue, popped: condition.redFlags.contains(.popHeard))
        let recent = sessions.compactMap(\.self).suffix(3)
        let clean = latest != nil && recent.count == 3 && !followUps.suffix(3).contains(.worse) && days >= floor
        switch tissue {
        case .tendon:
            if recentWorse >= 3 { return .clinician }
            if last >= 6 || worseTwice { return condition.phase > .acute ? .stepBack : .clinician }
            guard clean, recent.allSatisfy({ $0 <= Pain.okLine }),
                followUps.contains(.better) || recent.allSatisfy({ $0 <= 2 })
            else { return nil }
        case .pulley:
            if last >= 6 || worseTwice { return .clinician }
            if last >= 4 || followUps.last == .worse { return condition.phase > .acute ? .stepBack : nil }
            guard clean, recent.allSatisfy({ $0 <= 1 }) else { return nil }
        }
        return .advance
    }
}
