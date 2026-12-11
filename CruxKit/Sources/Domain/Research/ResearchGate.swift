public enum GateError: Error, Equatable, Sendable {
    /// Nothing survived review.
    case noSupportedExercises
    case reviewMismatch
    case invalidDose(Exercise.ID)
    case invalidPhase(String)
    case duplicateExercise(Exercise.ID)
}

/// Applies the review to a researched Program: keeps only claims backed by a verified, credible source,
/// only exercises with such a claim, and dosing within sane bounds.
public enum ResearchGate {
    public static func apply(_ review: Review, to program: Program) throws(GateError) -> Program {
        guard review.claimGrades.count == program.claims.count else { throw .reviewMismatch }
        try validate(program)

        var result = program
        let assessments = Dictionary(review.sources.map { ($0.sourceID, $0) }, uniquingKeysWith: { a, _ in a })
        result.sources = program.sources.compactMap { source in
            guard let a = assessments[source.id], a.credible else { return nil }
            var s = source
            s.kind = a.kind
            s.peerReviewed = a.peerReviewed
            return s
        }
        result.claims = zip(program.claims, review.claimGrades).map { claim, grade in
            var c = claim
            c.grade = grade
            return c
        }
        let kept = Set(result.exercises.map(\.id).filter { result.grade(of: $0) > .unsupported })
        guard !kept.isEmpty else { throw .noSupportedExercises }

        let backing = Set(result.sources.filter(\.counts).map(\.id))
        result.claims = result.claims.filter {
            $0.grade > .unsupported && !$0.exerciseIDs.isDisjoint(with: kept) && !backing.isDisjoint(with: $0.sourceIDs)
        }
        result.exercises = result.exercises.filter { kept.contains($0.id) }
        result.phases = result.phases.compactMap { phase in
            var p = phase
            p.items = phase.items.filter { kept.contains($0.exerciseID) }
            return p.items.isEmpty ? nil : p
        }
        return result
    }

    static func validate(_ program: Program) throws(GateError) {
        var seen: Set<Exercise.ID> = []
        for e in program.exercises {
            guard seen.insert(e.id).inserted else { throw .duplicateExercise(e.id) }
        }
        for phase in program.phases {
            guard (1...52).contains(phase.weeks), (1...7).contains(phase.sessionsPerWeek) else {
                throw .invalidPhase(phase.name)
            }
            for item in phase.items {
                guard seen.contains(item.exerciseID), (1...20).contains(item.sets), item.rest >= .zero,
                    item.rest <= .seconds(900), isSane(item.dose)
                else { throw .invalidDose(item.exerciseID) }
            }
        }
    }

    static func isSane(_ dose: Dose) -> Bool {
        switch dose {
        case .reps(let n): (1...100).contains(n)
        case .time(let t): t > .zero && t <= .seconds(3600)
        }
    }
}
