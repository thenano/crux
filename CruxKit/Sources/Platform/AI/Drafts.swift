import Domain
import Foundation

/// Wire shape of a researched Program (snake_case JSON). Decoded, then mapped into Domain types.
struct ProgramDraft: Codable, Sendable {
    struct ExerciseDraft: Codable, Sendable {
        let id, name: String
        let regions: [Region]
        let demand: Demand
        let mode: StepMode
        let sided: Bool
        let contraindications: [Region]
        let cues: [String]
        let mediaUrl: String?
        let variants: [VariantDraft]
    }

    struct VariantDraft: Codable, Sendable {
        let equipment: [String]
        let load: LoadKind
    }

    struct PhaseDraft: Codable, Sendable {
        let name: String
        let type: PhaseType
        let weeks, sessionsPerWeek: Int
        let exitCriteria: String?
        let deload: Bool
        /// Optional: replies and seeds from before phases were tagged.
        let healing: String?
        let items: [ItemDraft]
    }

    struct ItemDraft: Codable, Sendable {
        let exerciseId: String
        /// Optional when decoding: pastes and seeds from before slots had alternatives.
        let alternatives: [String]?
        let rotates: Bool?
        let sets: Int
        let doseKind: DoseKind
        let dose: Int
        let onSeconds: Int?
        let offSeconds: Int?
        let loadKind: LoadKind
        let loadKg: Double?
        let edgeMm: Int?
        let restSeconds: Int
        let targetRpe: Double
    }

    struct ClaimDraft: Codable, Sendable {
        let statement: String
        let exerciseIds, sourceIds: [String]
    }

    struct SourceDraft: Codable, Sendable {
        let id, title: String
        let authors: [String]
        let year: Int
        let kind: SourceKind
        let doi, url: String?
        let peerReviewed: Bool
    }

    let goal: String
    let exercises: [ExerciseDraft]
    let phases: [PhaseDraft]
    let claims: [ClaimDraft]
    let sources: [SourceDraft]

    /// Claims start ungraded and sources unchecked: the verifier and reviewer decide.
    func program(id: UUID) throws(DraftError) -> Program {
        var mapped: [ProgramPhase] = []
        for p in phases {
            var items: [Prescription] = []
            for item in p.items { items.append(try item.prescription()) }
            mapped.append(
                ProgramPhase(
                    name: p.name, type: p.type, weeks: p.weeks, sessionsPerWeek: p.sessionsPerWeek, items: items,
                    exitCriteria: p.exitCriteria.flatMap { $0.isEmpty ? nil : $0 }, deload: p.deload,
                    healing: RehabPhase.allCases.first { $0 < .healed && "\($0)" == p.healing }
                )
            )
        }
        return Program(
            id: id, goal: goal,
            exercises: exercises.map { e in
                Exercise(
                    id: e.id, name: e.name, regions: Set(e.regions), demand: e.demand, mode: e.mode,
                    variants: e.variants.map {
                        Variant(equipment: Set($0.equipment.map { Equipment($0) }), load: $0.load)
                    },
                    contraindications: Set(e.contraindications), sided: e.sided, cues: e.cues,
                    media: Self.webURL(e.mediaUrl)
                )
            },
            phases: mapped,
            claims: claims.map {
                Claim(
                    statement: $0.statement, exerciseIDs: Set($0.exerciseIds), sourceIDs: $0.sourceIds,
                    grade: .unsupported)
            },
            sources: sources.map {
                Source(
                    id: $0.id, title: $0.title, authors: $0.authors, year: $0.year, kind: $0.kind,
                    doi: $0.doi.flatMap { $0.isEmpty ? nil : $0 },
                    url: Self.webURL($0.url), peerReviewed: $0.peerReviewed
                )
            }
        )
    }

    /// Only https links with a host survive.
    static func webURL(_ string: String?) -> URL? {
        guard let string, let url = URL(string: string), url.scheme?.lowercased() == "https", url.host() != nil
        else { return nil }
        return url
    }
}

enum DoseKind: String, Codable, Sendable {
    case reps, seconds, intervals

    /// Missing interval times become 0, which the gate rejects.
    func dose(_ n: Int, on: Int?, off: Int?) -> Dose {
        switch self {
        case .reps: .reps(n)
        case .seconds: .time(.seconds(n))
        case .intervals: .intervals(reps: n, on: .seconds(on ?? 0), off: .seconds(off ?? 0))
        }
    }
}

enum DraftError: Error, Equatable {
    case invalidRPE(String)
}

extension ProgramDraft.ItemDraft {
    /// RPE outside 1...10 is rejected, not clamped.
    func prescription() throws(DraftError) -> Prescription {
        guard (1...10).contains(targetRpe) else { throw .invalidRPE(exerciseId) }
        return Prescription(
            exerciseID: exerciseId, sets: sets,
            dose: doseKind.dose(dose, on: onSeconds, off: offSeconds),
            load: Load(kind: loadKind, kg: loadKg, edgeMM: edgeMm), rest: .seconds(restSeconds),
            targetRPE: RPE(targetRpe), alternatives: alternatives ?? [], rotates: rotates ?? true
        )
    }
}

struct ReviewDraft: Codable, Sendable {
    struct AssessmentDraft: Codable, Sendable {
        let sourceId: String
        let kind: SourceKind
        let peerReviewed: Bool
        let sampleSize: Int?
        let conflictsOfInterest, credible: Bool
        let note: String
    }

    let sources: [AssessmentDraft]
    let claimGrades: [String]

    var review: Review {
        Review(
            sources: sources.map {
                SourceAssessment(
                    sourceID: $0.sourceId, kind: $0.kind, peerReviewed: $0.peerReviewed,
                    sampleSize: $0.sampleSize.flatMap { $0 > 0 ? $0 : nil },
                    conflictsOfInterest: $0.conflictsOfInterest, credible: $0.credible, note: $0.note
                )
            },
            claimGrades: claimGrades.map { name in EvidenceGrade.allCases.first { "\($0)" == name } ?? .unsupported }
        )
    }
}
