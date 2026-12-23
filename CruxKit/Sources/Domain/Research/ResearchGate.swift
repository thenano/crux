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
    /// Which part is over its limit (exercises, phases, items, claims, cues, variants, text).
    case tooLarge(String)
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
        return try spare(result, injured: Set(request.conditions.filter(\.isActive).compactMap(\.region)))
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

    /// Bounds on model output, so a runaway or hostile reply can't flood storage or the UI.
    static let limits = (exercises: 40, phases: 12, items: 30, claims: 60, cues: 10, variants: 8, text: 1000)

    static func checkSize(_ program: Program) throws(GateError) {
        let l = limits
        let texts =
            [program.goal] + program.claims.map(\.statement) + program.phases.map(\.name)
            + program.exercises.flatMap { [$0.name] + $0.cues } + program.sources.map(\.title)
        let over = [
            (program.exercises.count > l.exercises, "exercises"), (program.phases.count > l.phases, "phases"),
            (program.phases.contains { $0.items.count > l.items }, "items"),
            (program.claims.count > l.claims, "claims"),
            (program.exercises.contains { $0.cues.count > l.cues }, "cues"),
            (program.exercises.contains { $0.variants.count > l.variants }, "variants"),
            (texts.contains { $0.count > l.text }, "text"),
        ].first { $0.0 }
        if let over { throw .tooLarge(over.1) }
    }

    /// Drops exercises unsafe for these injured regions or left without support, and whatever only they used. A slot
    /// whose exercise is dropped falls to its first kept alternative.
    /// Also run on device with regions the request never carried, so nothing about them leaves the phone.
    public static func spare(_ program: Program, injured: Set<Region>) throws(GateError) -> Program {
        var result = program
        let safe = Specification<Exercise>.safe(with: injured) && .spares(injured)
        let kept = Set(
            result.exercises
                .filter { safe.isSatisfied(by: $0) && result.grade(of: $0.id) > .unsupported }
                .map(\.id)
        )
        guard !kept.isEmpty else { throw .noSupportedExercises }

        result.claims = result.claims.filter { $0.grade > .unsupported && !$0.exerciseIDs.isDisjoint(with: kept) }
        result.exercises = result.exercises.filter { kept.contains($0.id) }
        result.phases = result.phases.compactMap { phase in
            var p = phase
            p.items = phase.items.compactMap { item in
                let options = ([item.exerciseID] + item.alternatives).filter(kept.contains)
                guard let first = options.first else { return nil }
                var slot = item
                slot.exerciseID = first
                slot.alternatives = Array(options.dropFirst())
                return slot
            }
            return p.items.isEmpty ? nil : p
        }
        return result
    }

    public static func validate(_ program: Program) throws(GateError) {
        guard program.sources.count <= maxSources else { throw .tooManySources }
        try checkSize(program)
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
                    (seen.contains(item.exerciseID), "unknown exercise"),
                    (item.alternatives.allSatisfy(seen.contains), "unknown alternative"),
                    ((1...20).contains(item.sets), "sets"),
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
        case .intervals(let reps, let on, let off):
            (1...100).contains(reps) && on > .zero && (.zero...Duration.seconds(600)).contains(off)
                && on * reps + off * (reps - 1) <= .seconds(3600)
        }
    }

    /// One continuous hang: the whole time, or one interval hold.
    static func hold(_ dose: Dose) -> Duration? {
        switch dose {
        case .reps: nil
        case .time(let t): t
        case .intervals(_, let on, _): on
        }
    }

    /// Load bounds; finger hangs at most 60 s.
    static func isSane(_ load: Load, _ dose: Dose) -> Bool {
        if let mm = load.edgeMM {
            guard (6...40).contains(mm) else { return false }
            if let hold = Self.hold(dose), hold > .seconds(60) { return false }
        }
        return switch load {
        case .bodyweight, .band: true
        case .addedKg(let kg), .edge(_, let kg): (-60...60).contains(kg)
        case .weight(let kg): (0...200).contains(kg)
        case .edgeLift(_, let kg): (0...150).contains(kg)
        }
    }
}
