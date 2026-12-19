import Foundation

/// Finds bundled Programs for a goal in the user's words, before any research runs: ranked by shared words, best first.
/// Empty means nothing fits and the goal needs research.
public struct ProgramMatch: Sendable {
    let programs: [Program]

    public init(_ programs: [Program]) {
        self.programs = programs
    }

    public func matches(_ text: String) -> [Program] {
        let wanted = text.words(stemmed: true).subtracting(Self.ignored)
        return programs.map { ($0, $0.goal.words(stemmed: true).intersection(wanted).count) }
            .enumerated()
            .filter { $0.element.1 > 0 }
            .sorted { ($1.element.1, $0.offset) < ($0.element.1, $1.offset) }
            .map(\.element.0)
    }

    /// Too common in climbing goals to tell Programs apart.
    static let ignored: Set<String> = [
        "a", "an", "and", "the", "for", "of", "on", "to", "in", "my", "with", "at", "or", "i", "want",
        "climb", "climbing", "climber", "sport", "rehab", "return", "training", "plan", "pain", "fun", "get",
    ]
}
