import Foundation

/// Post-session "amount" answers → a set more or less on every exercise outside rehab. One answer is noise; two in a
/// row since the last answered suggestion is a trend. Steps of one set, within ±`limit`; region caps still apply.
public struct VolumeRule: Sendable {
    public static let limit = 2

    public init() {}

    public func suggest(_ logs: [SessionLog], since: Date, offset: Int) -> PlanEdit? {
        let answers = logs.filter { $0.date > since }.sorted { $0.date < $1.date }.compactMap(\.volume).suffix(2)
        guard answers.count == 2, answers.first == answers.last else { return nil }
        switch answers.last! {
        case .tooMuch where offset > -Self.limit: return .sets(offset - 1)
        case .more where offset < Self.limit: return .sets(offset + 1)
        default: return nil
        }
    }

    /// `sets` with the offset, never below one.
    public static func sets(_ sets: Int, offset: Int) -> Int { max(1, sets + offset) }
}
