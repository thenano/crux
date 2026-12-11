public enum GateError: Error, Equatable, Sendable {
    /// Nothing survived review.
    case noSupportedExercises
    case reviewMismatch
    case tooManySources
    /// Exercise and the rule it broke, so a rejected draft can be diagnosed.
    case invalidDose(Exercise.ID, String)
    case invalidPhase(String)
    case duplicateExercise(Exercise.ID)
    case duplicateSource(Source.ID)
}

/// Applies the review to a researched Program. Keeps only claims backed by a verified (or, for practitioner
/// links, reviewer-confirmed) credible source, graded no higher than that source's kind allows; only exercises
/// with such a claim and not contraindicated by the user's conditions; dosing within bounds.
public enum ResearchGate {
    public static let maxSources = 30

    public static func apply(
        _ review: Review, to program: Program, for request: ResearchRequest
    ) throws(GateError) -> Program {
        guard review.claimGrades.count == program.claims.count else { throw .reviewMismatch }
        try validate(program)

        var result = program
        let assessments = Dictionary(review.sources.map { ($0.sourceID, $0) }, uniquingKeysWith: { a, _ in a })
        result.sources = program.sources.compactMap { source in
            guard let a = assessments[source.id], a.credible else { return nil }
            var s = source
            s.kind = a.kind
            s.peerReviewed = a.peerReviewed
            if s.verification == .unchecked, s.kind == .practitioner, s.url != nil { s.verification = .reviewed }
            return s
        }
        let counting = Dictionary(uniqueKeysWithValues: result.sources.filter(\.counts).map { ($0.id, $0.kind) })
        result.claims = zip(program.claims, review.claimGrades).map { claim, grade in
            var c = claim
            let ceiling = claim.sourceIDs.compactMap { counting[$0] }.map(cap).max() ?? .unsupported
            c.grade = min(grade, ceiling)
            return c
        }
        let injured = Set(request.conditions.filter { $0.phase < .healed }.map(\.region))
        let kept = Set(
            result.exercises
                .filter { $0.contraindications.isDisjoint(with: injured) && result.grade(of: $0.id) > .unsupported }
                .map(\.id)
        )
        guard !kept.isEmpty else { throw .noSupportedExercises }

        result.claims = result.claims.filter { $0.grade > .unsupported && !$0.exerciseIDs.isDisjoint(with: kept) }
        result.exercises = result.exercises.filter { kept.contains($0.id) }
        result.phases = result.phases.compactMap { phase in
            var p = phase
            p.items = phase.items.filter { kept.contains($0.exerciseID) }
            return p.items.isEmpty ? nil : p
        }
        return result
    }

    /// Highest grade a source of this kind can support.
    static func cap(_ kind: SourceKind) -> EvidenceGrade {
        switch kind {
        case .systematicReview, .rct: .high
        case .cohort, .caseSeries: .low
        case .practitioner: .practitioner
        case .opinion: .opinion
        }
    }

    public static func validate(_ program: Program) throws(GateError) {
        guard program.sources.count <= maxSources else { throw .tooManySources }
        var sourceIDs: Set<Source.ID> = []
        for s in program.sources {
            guard sourceIDs.insert(s.id).inserted else { throw .duplicateSource(s.id) }
        }
        var seen: Set<Exercise.ID> = []
        for e in program.exercises {
            guard seen.insert(e.id).inserted else { throw .duplicateExercise(e.id) }
        }
        for phase in program.phases {
            guard (1...52).contains(phase.weeks), (1...7).contains(phase.sessionsPerWeek) else {
                throw .invalidPhase(phase.name)
            }
            for item in phase.items {
                let broken = [
                    (seen.contains(item.exerciseID), "unknown exercise"), ((1...20).contains(item.sets), "sets"),
                    (item.rest >= .zero && item.rest <= .seconds(900), "rest"), (isSane(item.dose), "dose"),
                    (isSane(item.load, item.dose), "load"),
                ].first { !$0.0 }
                if let broken { throw .invalidDose(item.exerciseID, broken.1) }
            }
        }
    }

    static func isSane(_ dose: Dose) -> Bool {
        switch dose {
        case .reps(let n): (1...100).contains(n)
        case .time(let t): t > .zero && t <= .seconds(3600)
        }
    }

    /// Load bounds; finger hangs at most 60 s.
    static func isSane(_ load: Load, _ dose: Dose) -> Bool {
        switch load {
        case .bodyweight, .band: return true
        case .addedKg(let kg): return (-60...60).contains(kg)
        case .weight(let kg): return (0...200).contains(kg)
        case .edge(let mm, let kg):
            guard (6...40).contains(mm), (-60...60).contains(kg) else { return false }
            if case .time(let t) = dose { return t <= .seconds(60) }
            return true
        case .edgeLift(let mm, let kg):
            guard (6...40).contains(mm), (0...150).contains(kg) else { return false }
            if case .time(let t) = dose { return t <= .seconds(60) }
            return true
        }
    }
}
