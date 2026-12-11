import Foundation

/// Strength of support for a claim, weakest first.
public enum EvidenceGrade: Int, CaseIterable, Codable, Sendable, Comparable {
    case unsupported, opinion, practitioner, low, moderate, high

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum SourceKind: String, Codable, Sendable {
    case systematicReview, rct, cohort, caseSeries, practitioner, opinion
}

/// Source check result. `resolved`: DOI found and metadata matches. `reviewed`: practitioner link with no DOI,
/// confirmed by the independent reviewer (the device never fetches model-supplied URLs).
public enum Verification: String, Codable, Sendable {
    case unchecked, resolved, reviewed, mismatch, retracted
}

/// A study, book, or practitioner protocol cited by a Program.
public struct Source: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var title: String
    public var authors: [String]
    public var year: Int
    public var kind: SourceKind
    public var doi: String?
    public var url: URL?
    public var peerReviewed: Bool
    public var verification: Verification

    public init(
        id: String, title: String, authors: [String], year: Int, kind: SourceKind, doi: String? = nil,
        url: URL? = nil, peerReviewed: Bool, verification: Verification = .unchecked
    ) {
        self.id = id
        self.title = title
        self.authors = authors
        self.year = year
        self.kind = kind
        self.doi = doi
        self.url = url
        self.peerReviewed = peerReviewed
        self.verification = verification
    }

    /// Only verified sources count as support.
    public var counts: Bool { verification == .resolved || verification == .reviewed }
}

/// A statement in a Program ("eccentric wrist extension reduces lateral elbow pain"), the exercises it backs,
/// its sources, and the reviewer's grade.
public struct Claim: Hashable, Codable, Sendable {
    public var statement: String
    public var exerciseIDs: Set<Exercise.ID>
    public var sourceIDs: [Source.ID]
    public var grade: EvidenceGrade

    public init(statement: String, exerciseIDs: Set<Exercise.ID>, sourceIDs: [Source.ID], grade: EvidenceGrade) {
        self.statement = statement
        self.exerciseIDs = exerciseIDs
        self.sourceIDs = sourceIDs
        self.grade = grade
    }
}
